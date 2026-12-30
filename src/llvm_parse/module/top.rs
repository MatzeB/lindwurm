//! The token-driven top level of the module reader (Python `Parser.parse`,
//! `_parse_define`, `_parse_function_body` and the definitions of the module): each
//! statement read from the tokens into the module's records, then the module finished as the
//! old line reader finished it ([`finish_module`]).
use super::front::{
    context_type_unprepared, defined_name, metadata_operand, parse_instruction_tokens, word,
};
use super::globals::{GlobalDefinition, parse_function_header, parse_global_definition};
use super::*;
use crate::llvm_ir::{GroupUsers, MetadataAttachment};
use crate::llvm_parse::parser::{PResult, Parser};
use crate::llvm_parse::scanner::Token;

/// The braces of `{ ... }` stripped from a group's spelling.
fn inside_braces(spelling: &[u8]) -> &[u8] {
    spelling
        .strip_prefix(b"{")
        .and_then(|inner| inner.strip_suffix(b"}"))
        .unwrap_or(spelling)
        .trim_ascii()
}

/// A label as the module names a block.
fn label_name(p: &Parser<'_>) -> PResult<Option<ValueName>> {
    Ok(match &p.t {
        Token::Label(name) => Some(ValueName::Named(name.to_vec())),
        Token::LabelId(digits) => Some(ValueName::Number(
            digits.parse().map_err(|_| p.error("invalid block name"))?,
        )),
        _ => None,
    })
}

fn pool_index(index: usize) -> u32 {
    u32::try_from(index).expect("fewer than 2^32 operands in a function")
}

fn record_user(
    users: &mut Vec<GroupUsers>,
    group: usize,
    list: impl FnOnce(&mut GroupUsers) -> &mut Vec<usize>,
    slot: usize,
) {
    if users.len() <= group {
        users.resize_with(group + 1, GroupUsers::default);
    }
    let slots = list(&mut users[group]);
    if slots.last().is_none_or(|&last| last < slot) {
        slots.push(slot);
    } else if let Err(place) = slots.binary_search(&slot) {
        slots.insert(place, slot);
    }
}

fn set_layout(graph: &mut Module, value: Vec<u8>, p: &Parser<'_>) -> PResult<()> {
    if !value.is_ascii() {
        return Err(error(0, "Data layout must be ASCII"));
    }
    let specification = String::from_utf8(value).expect("ASCII");
    let layout =
        super::super::parse_data_layout(&specification).map_err(|e| p.error(e.to_string()))?;
    graph.set_target_data_layout_with_text(layout, specification);
    Ok(())
}

/// Read `input` into a module, statement by statement.
pub(super) fn parse_module_tokens(
    input: &[u8],
    verify: bool,
    options: ParseOptions,
    resolve_target: Option<TargetResolver>,
) -> Result<Module, ParseError> {
    crate::llvm_ir::PYTHON_DECLARATIONS.with(|flag| flag.set(options.python_declarations));
    let _recording = text_order::Recording::start();
    DETACHED_BLOCK_LABELS.with(|flag| flag.set(options.detached_block_labels));
    let mut graph = Module::new();
    let mut group_users = Vec::new();
    graph.set_python_constant_pooling(options.python_constant_pooling);
    graph.defer_type_names();
    graph.defer_instruction_metadata_contracts(true);
    graph.defer_metadata_scopes(true);
    // LLVM IR spends about 60 bytes on an instruction, and has about as many values and more than
    // twice as many operands. Room that stays unused is never touched; a table that grows is copied.
    graph.reserve(input.len() / 48, input.len() / 48, input.len() / 24);
    let mut p = Parser::new(input)?;
    let mut function_names = HashSet::default();
    let mut global_names = HashMap::default();
    let mut pending_functions = Vec::new();
    let mut pending_globals = Vec::new();
    let mut pending_indirect_symbols = Vec::new();
    let mut pending_metadata_values = Vec::new();
    let mut pending_use_list_orders = Vec::new();
    let mut next_unnamed_global = 0_u64;
    let mut target_resolved = false;
    let mut layout_error = None;
    loop {
        // Python resolves the last headers together. Record a valid layout
        // in input order, but report its errors only after checking the triple.
        if !target_resolved
            && !matches!(p.t, Token::Keyword("target" | "source_filename"))
            && let Some(resolve) = resolve_target
        {
            resolve(graph.target_triple().unwrap_or_default()).map_err(|message| ParseError {
                line: 0,
                message,
                target_header: true,
            })?;
            if let Some(error) = layout_error {
                return Err(error);
            }
            target_resolved = true;
        }
        let line = p.line;
        text_order::set_line(line);
        // A function body reports against its own tokens; everything else is about one
        // definition, and said where that starts (Python's `_error_line`).
        p.error_line = (!matches!(p.t, Token::Keyword("define"))).then_some(line);
        match &p.t {
            Token::Eos => break,
            Token::SummaryId(digits) => {
                let number = digits
                    .parse::<u64>()
                    .map_err(|_| p.error("invalid summary number"))?;
                p.next()?;
                p.expect("=")?;
                // `kind:` scans as a label.
                let Token::Label(kind) = &p.t else {
                    return Err(p.error(format!("Expected summary kind, got '{}'", p.t)));
                };
                let kind = std::str::from_utf8(kind)
                    .ok()
                    .and_then(|kind| kind.parse::<SummaryKind>().ok())
                    .ok_or_else(|| p.error("unknown summary kind"))?;
                p.next()?;
                let start = p.start;
                if p.is_punct("(") {
                    p.skip_group()?;
                } else {
                    p.next()?;
                }
                let value = p.spelling(start);
                let definition = super::super::summary::parse_summary_definition(
                    &mut graph, kind, &value, line,
                )?;
                graph
                    .define_summary(number, definition)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            Token::Keyword("uselistorder") | Token::Identifier("uselistorder_bb") => {
                let text = use_list_order_text(&mut p)?;
                pending_use_list_orders.push(parse_use_list_order(&text, line, None, &mut graph)?);
            }
            Token::Keyword("source_filename") => {
                p.next()?;
                p.expect("=")?;
                let Token::StringLiteral(value) = &p.t else {
                    return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
                };
                graph.set_source_filename(value.to_vec());
                p.next()?;
            }
            Token::Keyword("target") => {
                if target_resolved {
                    return Err(ParseError {
                        line,
                        message: "Target definitions must precede module definitions".into(),
                        target_header: true,
                    });
                }
                p.next()?;
                let kind = word(&p).unwrap_or_default();
                if !matches!(kind, "datalayout" | "triple") {
                    return Err(
                        p.error(format!("Expected 'triple' or 'datalayout', got '{}'", p.t))
                    );
                }
                p.next()?;
                p.expect("=")?;
                let Token::StringLiteral(value) = &p.t else {
                    return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
                };
                let value = value.to_vec();
                if kind == "datalayout" {
                    let result = set_layout(&mut graph, value, &p);
                    if resolve_target.is_some() {
                        layout_error = result.err().map(|e| ParseError {
                            line: 0,
                            message: e.message,
                            target_header: true,
                        });
                    } else {
                        result?;
                    }
                    p.spaces = module_address_spaces(&graph);
                } else {
                    graph.set_target_triple(value);
                }
                p.next()?;
            }
            Token::Keyword("module") => {
                p.next()?;
                p.expect("asm")?;
                let mut options = Vec::new();
                if p.eat_punct("(")? {
                    while !p.eat_punct(")")? {
                        p.error_on_eos()?;
                        // `name:` scans as a label.
                        let Token::Label(key) = &p.t else {
                            return Err(p.error("expected 'name:' in module asm options"));
                        };
                        let key = key.to_vec();

                        p.next()?;
                        let Token::StringLiteral(value) = &p.t else {
                            return Err(p.error("expected string in module asm options"));
                        };
                        options.push((key, value.to_vec()));
                        p.next()?;
                        p.eat_punct(",")?;
                    }
                }
                let Token::StringLiteral(value) = &p.t else {
                    return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
                };
                graph.add_module_asm_with_options(value.to_vec(), options);
                p.next()?;
            }
            Token::ComdatName(name) => {
                let name = ComdatName::from(name.to_vec());
                p.next()?;
                p.expect("=")?;
                p.expect("comdat")?;
                let kind = word(&p)
                    .and_then(|kind| kind.parse::<ComdatSelectionKind>().ok())
                    .ok_or_else(|| p.error(format!("Unknown selection kind '{}'", p.t)))?;
                p.next()?;
                graph
                    .add_comdat(name, kind)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            Token::ValueName(_) | Token::ValueId(_) => {
                let name = match defined_name(&mut p)? {
                    Some(ValueName::Named(bytes)) => TypeName::Named(bytes),
                    Some(ValueName::Number(number)) => TypeName::Number(
                        u32::try_from(number).map_err(|_| p.error("invalid type name"))?,
                    ),
                    None => unreachable!("a value name"),
                };
                p.expect("=")?;
                p.expect("type")?;
                if graph.type_definition(&name).is_some() {
                    return Err(p.error(format!(
                        "Redefinition of type '%{}'",
                        text_order::display_name(&name)
                    )));
                }
                let body = if p.eat_keyword("opaque")? {
                    None
                } else {
                    Some(context_type_unprepared(&mut p, graph.types_mut())?)
                };
                graph
                    .add_type_definition(name, body)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            Token::Punct("!") => {
                // `!N = [distinct] node`
                p.next()?;
                let Token::Integer(number) = p.t else {
                    return Err(p.error(format!("Expected IntegerLiteral, got '{}'", p.t)));
                };
                let number = number
                    .to_u64()
                    .ok_or_else(|| p.error("invalid metadata number"))?;
                p.next()?;
                p.expect("=")?;
                let distinct = p.eat_keyword("distinct")?;
                let start = p.start;
                p.skip_metadata()?;
                let body = p.spelling(start);
                let owner = graph.metadata_reference(number);
                let data = parse_metadata_data(
                    &mut graph,
                    owner,
                    &body,
                    line,
                    &mut pending_metadata_values,
                )?;
                graph
                    .define_metadata(number, distinct, data)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            Token::MetadataName(name) => {
                // `!name = !{!1, ...}`
                let name = MetadataName::from(name.to_vec());
                p.next()?;
                p.expect("=")?;
                p.expect("!")?;
                p.expect("{")?;
                let mut operands = Vec::new();
                if !p.eat_punct("}")? {
                    loop {
                        let start = p.start;
                        p.skip_metadata()?;
                        let entry = p.spelling(start);
                        operands.push(parse_metadata_node(
                            &mut graph,
                            &entry,
                            line,
                            &mut pending_metadata_values,
                        )?);
                        if p.eat_punct("}")? {
                            break;
                        }
                        p.expect(",")?;
                    }
                }
                if let Some(id) = graph.named_metadata_id(name.clone()) {
                    let mut combined = graph
                        .named_metadata(id)
                        .map_err(|err| error(line, format!("{err:?}")))?
                        .operands
                        .clone();
                    combined.extend(operands);
                    graph
                        .set_named_metadata_operands(id, combined)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                } else {
                    graph
                        .add_named_metadata(name, operands)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                }
            }
            Token::Keyword("attributes") => {
                p.next()?;
                let Token::AttrGroupId(digits) = p.t else {
                    return Err(p.error(format!("Expected AttrGroupID, got '{}'", p.t)));
                };
                let number = digits
                    .parse::<u64>()
                    .map_err(|_| p.error("invalid attribute group number"))?;
                p.next()?;
                p.expect("=")?;
                let start = p.start;
                if !p.is_punct("{") {
                    return Err(p.error(format!("Expected '{{', got '{}'", p.t)));
                }
                p.skip_group()?;
                let spelling = p.spelling(start);
                let body = inside_braces(&spelling);
                let mut groups = Vec::new();
                let mut attributes = Vec::new();
                parse_attribute_suffix(
                    graph.types_mut(),
                    body,
                    line,
                    &mut groups,
                    &mut attributes,
                    p.spaces,
                )?;
                if !groups.is_empty() {
                    return Err(error(line, "attribute group cannot reference a group"));
                }
                graph
                    .define_attribute_group_with_users(number, attributes, Some(&group_users))
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            Token::Symbol(_) | Token::SymbolId(_) => {
                match parse_global_definition(&mut p, &mut graph)? {
                    GlobalDefinition::Indirect(ParsedIndirectSymbol {
                        name,
                        kind,
                        value_type,
                        target_type,
                        target,
                        properties,
                        metadata,
                    }) => {
                        let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
                        if global_names.contains_key(&name) {
                            return Err(error(line, format!("duplicate global @{name}")));
                        }
                        let id = graph
                            .add_indirect_symbol(
                                name.clone(),
                                kind,
                                value_type,
                                target_type,
                                properties,
                            )
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        for (kind, spelling) in metadata {
                            let node = parse_metadata_node(
                                &mut graph,
                                &spelling,
                                line,
                                &mut pending_metadata_values,
                            )?;
                            graph
                                .attach_indirect_symbol_metadata(id, kind, node)
                                .map_err(|err| error(line, format!("{err:?}")))?;
                        }
                        let symbol = graph.indirect_symbol(id).unwrap();
                        pending_indirect_symbols.push(PendingIndirectSymbol {
                            slot: symbol.target,
                            ty: target_type,
                            spelling: target,
                            line,
                            types: graph.named_types().len(),
                        });
                        global_names.insert(name, symbol.value);
                    }
                    GlobalDefinition::Variable(ParsedGlobal {
                        name,
                        ty,
                        constant,
                        initializer,
                        alignment,
                        mut properties,
                        comdat,
                        metadata,
                        attribute_groups,
                        attributes,
                    }) => {
                        properties.comdat = comdat
                            .map(|name| {
                                graph
                                    .comdat_reference(name)
                                    .map_err(|err| error(line, format!("{err:?}")))
                            })
                            .transpose()?;
                        let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
                        if global_names.contains_key(&name) {
                            return Err(error(line, format!("duplicate global @{name}")));
                        }
                        let id = graph
                            .add_global_with_properties(
                                name.clone(),
                                ty,
                                constant,
                                initializer.is_some(),
                                properties,
                            )
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        graph
                            .set_global_alignment(id, alignment)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        for (kind, spelling) in metadata {
                            let node = parse_metadata_node(
                                &mut graph,
                                &spelling,
                                line,
                                &mut pending_metadata_values,
                            )?;
                            graph
                                .attach_global_metadata(id, kind, node)
                                .map_err(|err| error(line, format!("{err:?}")))?;
                        }
                        for number in attribute_groups {
                            let group = graph.attribute_group_reference(number);
                            graph
                                .add_global_attribute_group(id, group)
                                .map_err(|err| error(line, format!("{err:?}")))?;
                            record_user(
                                &mut group_users,
                                group.slot(),
                                |u| &mut u.globals,
                                id.slot(),
                            );
                        }
                        for attribute in attributes {
                            graph
                                .add_global_attribute(id, attribute)
                                .map_err(|err| error(line, format!("{err:?}")))?;
                        }
                        global_names.insert(name, graph.global(id).unwrap().value);
                        if let Some(spelling) = initializer {
                            pending_globals.push(PendingGlobal {
                                slot: graph.global(id).unwrap().initializer.unwrap(),
                                ty,
                                spelling,
                                line,
                                types: graph.named_types().len(),
                                definition: true,
                            });
                        }
                    }
                }
            }
            Token::Keyword("define" | "declare") => {
                let ParsedHeader {
                    name,
                    return_type,
                    parameters,
                    variadic,
                    declaration,
                    calling_convention,
                    mut properties,
                    comdat,
                    data,
                    metadata,
                    attributes,
                    return_attributes,
                    attribute_groups,
                } = parse_function_header(&mut p, &mut graph)?;
                properties.comdat = comdat
                    .map(|name| {
                        graph
                            .comdat_reference(name)
                            .map_err(|err| error(line, format!("{err:?}")))
                    })
                    .transpose()?;
                let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
                if !function_names.insert(name.clone()) || global_names.contains_key(&name) {
                    return Err(error(line, format!("duplicate function @{name}")));
                }
                let function = graph
                    .add_function_signature(name, return_type, variadic, declaration)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                graph
                    .set_function_calling_convention(function, calling_convention)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                graph
                    .set_function_properties(function, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                graph
                    .set_function_attributes(function, attributes)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                graph
                    .set_return_attributes(function, return_attributes)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                for number in attribute_groups {
                    let group = graph.attribute_group_reference(number);
                    graph
                        .add_function_attribute_group(function, group)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    record_user(
                        &mut group_users,
                        group.slot(),
                        |u| &mut u.functions,
                        function.slot(),
                    );
                }
                for (kind, ty, spelling) in data {
                    let slot = graph
                        .add_function_data(function, kind, ty)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    pending_globals.push(PendingGlobal {
                        slot,
                        ty,
                        spelling,
                        line,
                        types: graph.named_types().len(),
                        definition: false,
                    });
                }
                for (kind, spelling) in metadata {
                    let node = parse_metadata_node(
                        &mut graph,
                        &spelling,
                        line,
                        &mut pending_metadata_values,
                    )?;
                    graph
                        .attach_function_metadata(function, kind, node)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                }
                let function_value = graph.function(function).unwrap().value;
                let symbol_name = graph.value_name(function_value).unwrap().unwrap().clone();
                global_names.insert(symbol_name, function_value);
                let mut named = LocalTable::default();
                let mut next_number = 0_u64;
                for (index, (ty, name, attributes)) in parameters.into_iter().enumerate() {
                    let name = if declaration {
                        name
                    } else {
                        Some(source_value_name(name, &mut next_number, line)?)
                    };
                    let value = graph
                        .add_argument(function, ty, name.clone())
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    graph
                        .set_argument_attributes(function, index, attributes)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    if let Some(name) = name
                        && named.insert(name.clone(), value).is_some()
                    {
                        return Err(error(line, format!("duplicate local %{name}")));
                    }
                }
                if declaration {
                    continue;
                }
                p.expect("{")?;
                let mut pending = Vec::new();
                let mut direct_calls = Vec::new();
                let mut pending_operands = Vec::new();
                let mut spellings = Vec::new();
                let mut pending_debug_records = Vec::new();
                let metadata_start = pending_metadata_values.len();
                let use_order_start = pending_use_list_orders.len();
                let mut current_block = None;
                p.error_line = None;
                loop {
                    let line = p.line;
                    text_order::set_line(line);
                    if p.eat_punct("}")? {
                        break;
                    }
                    if matches!(
                        p.t,
                        Token::Keyword("uselistorder") | Token::Identifier("uselistorder_bb")
                    ) {
                        let text = use_list_order_text(&mut p)?;
                        pending_use_list_orders.push(parse_use_list_order(
                            &text,
                            line,
                            Some(function),
                            &mut graph,
                        )?);
                        continue;
                    }
                    if let Some(label) = label_name(&p)? {
                        p.next()?;
                        let source_name =
                            source_value_name(Some(label.clone()), &mut next_number, line)?;
                        let block = graph
                            .append_block(function, Some(source_name.clone()))
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        let value = graph.block(block).unwrap().value;
                        if named.insert(source_name, value).is_some() {
                            return Err(error(line, format!("duplicate local %{label}")));
                        }
                        current_block = Some(block);
                        continue;
                    }
                    // Only a '}' ends the body, as in LLVM's parseFunctionBody; a label just read
                    // is defined first, so that it is the only error.
                    if p.t == Token::Eos {
                        return Err(error(
                            line,
                            "Found end of file when expecting more instructions",
                        ));
                    }
                    let block = if let Some(block) = current_block {
                        block
                    } else {
                        let name = source_value_name(None, &mut next_number, line)?;
                        let block = graph
                            .append_block(function, Some(name.clone()))
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        let value = graph.block(block).unwrap().value;
                        if named.insert(name.clone(), value).is_some() {
                            return Err(error(line, format!("duplicate local %{name}")));
                        }
                        current_block = Some(block);
                        block
                    };
                    if let Token::DbgRecordName(kind) = p.t {
                        // `#dbg_value(<metadata>, ...)`
                        let kind = kind
                            .parse::<DebugRecordKind>()
                            .map_err(|_| p.error("unknown debug record kind"))?;
                        p.next()?;
                        p.expect("(")?;
                        let mut arguments = SmallVec::new();
                        if !p.eat_punct(")")? {
                            loop {
                                arguments.push(metadata_operand(&mut p, graph.types_mut())?);
                                if p.eat_punct(")")? {
                                    break;
                                }
                                p.expect(",")?;
                            }
                        }
                        if arguments.len() != kind.argument_count() {
                            return Err(error(line, "wrong debug record argument count"));
                        }
                        let id = graph
                            .append_debug_record(block, kind)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                        pending_debug_records.push(PendingDebugRecord {
                            id,
                            arguments,
                            line,
                        });
                        continue;
                    }
                    let parsed = parse_instruction_tokens(&mut p, &mut graph)?;
                    let result_source_name = parsed
                        .result_type
                        .as_ref()
                        .map(|_| source_value_name(parsed.name.clone(), &mut next_number, line))
                        .transpose()?;
                    let result = parsed
                        .result_type
                        .zip(result_source_name.as_ref().cloned())
                        .map(|(ty, name)| (ty, Some(name)));
                    let id = graph
                        .append_instruction(block, parsed.opcode, result, parsed.operands.len())
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    let mut metadata = Vec::with_capacity(parsed.metadata.len());
                    for (kind, spelling) in parsed.metadata {
                        let node = parse_metadata_node(
                            &mut graph,
                            &spelling,
                            line,
                            &mut pending_metadata_values,
                        )?;
                        metadata.push(MetadataAttachment { kind, node });
                    }
                    if !metadata.is_empty() {
                        graph
                            .set_instruction_metadata(id, metadata)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if parsed.flags != IntegerFlags::default() {
                        graph
                            .set_integer_flags(id, parsed.flags)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if parsed.fast_math_flags != FastMathFlags::default()
                        && parsed.call_properties.is_none()
                    {
                        graph
                            .set_fast_math_flags(id, parsed.fast_math_flags)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if parsed.cast_flags != CastFlags::default() {
                        graph
                            .set_cast_flags(id, parsed.cast_flags)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(properties) = parsed.icmp_properties {
                        graph
                            .set_icmp_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(properties) = parsed.fcmp_properties {
                        graph
                            .set_fcmp_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(properties) = parsed.gep_properties {
                        graph
                            .set_gep_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(indices) = parsed.aggregate_indices {
                        graph
                            .set_aggregate_indices(id, indices)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    let sync_scope = parsed.sync_scope.map(|name| graph.intern_sync_scope(name));
                    if let Some(properties) = parsed.landing_pad_properties {
                        graph
                            .set_landing_pad_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(properties) = parsed.catch_switch_properties {
                        graph
                            .set_catch_switch_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(mut properties) = parsed.memory_properties {
                        if let Some(atomic) = &mut properties.atomic {
                            atomic.sync_scope = sync_scope;
                        }
                        graph
                            .set_memory_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(mut properties) = parsed.fence_properties {
                        properties.sync_scope = sync_scope;
                        graph
                            .set_fence_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(mut properties) = parsed.cmpxchg_properties {
                        properties.sync_scope = sync_scope;
                        graph
                            .set_cmpxchg_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(mut properties) = parsed.atomic_rmw_properties {
                        properties.atomic.sync_scope = sync_scope;
                        graph
                            .set_atomic_rmw_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(properties) = parsed.alloca_properties {
                        graph
                            .set_alloca_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(mut properties) = parsed.call_properties {
                        for number in parsed.call_attribute_groups {
                            let group = graph.attribute_group_reference(number);
                            properties.attribute_groups.push(group);
                            record_user(
                                &mut group_users,
                                group.slot(),
                                |u| &mut u.calls,
                                id.slot(),
                            );
                        }
                        graph
                            .set_call_properties(id, properties)
                            .map_err(|err| error(line, format!("{err:?}")))?;
                    }
                    if let Some(name) = result_source_name {
                        let value = graph.instruction(id).unwrap().result.unwrap();
                        if named.insert(name.clone(), value).is_some() {
                            return Err(error(line, format!("duplicate local %{name}")));
                        }
                    }
                    if parsed.opcode.is_call_like()
                        && parsed
                            .operands
                            .first()
                            .is_some_and(|(_, s)| s.starts_with(b"@"))
                    {
                        direct_calls.push(pool_index(pending.len()));
                    }
                    pending.push(PendingInstruction {
                        id,
                        first_operand: pool_index(pending_operands.len()),
                        line,
                    });
                    pending_operands.extend(parsed.operands.into_iter().map(|(ty, spelling)| {
                        let source = if ty != TypeRef::METADATA
                            && let Some(digits) = spelling.strip_prefix(b"%")
                            && digits.first().is_some_and(u8::is_ascii_digit)
                            && (digits.len() == 1 || !digits.starts_with(b"0"))
                            && let Ok(number) = digits.parse_ascii::<u32>()
                        {
                            OperandSource::Number(number)
                        } else {
                            let index = pool_index(spellings.len());
                            spellings.push(spelling);
                            OperandSource::Text(index)
                        };
                        (ty, source)
                    }));
                    if graph.instruction(id).unwrap().opcode.is_terminator() {
                        current_block = None;
                    }
                }
                let named = std::rc::Rc::new(named);
                for value in &mut pending_metadata_values[metadata_start..] {
                    value.locals = Some(named.clone());
                }
                for order in &mut pending_use_list_orders[use_order_start..] {
                    order.locals = Some(named.clone());
                }
                // They stay until the whole text is read.
                pending.shrink_to_fit();
                pending_operands.shrink_to_fit();
                spellings.shrink_to_fit();
                pending_functions.push(PendingFunction {
                    named,
                    instructions: pending,
                    operands: pending_operands,
                    spellings,
                    direct_calls,
                    debug_records: pending_debug_records,
                    types: graph.named_types().len(),
                });
            }
            _ => return Err(p.error(format!("Expected global, got '{}'", p.t))),
        }
    }
    drop(group_users);
    finish_module(
        graph,
        global_names,
        pending_functions,
        pending_globals,
        pending_indirect_symbols,
        pending_metadata_values,
        pending_use_list_orders,
        verify,
        &options,
    )
}

/// A `uselistorder` directive as text, for the module's reader of it: up to the `}` of its
/// index list.
fn use_list_order_text(p: &mut Parser<'_>) -> PResult<Vec<u8>> {
    let start = p.start;
    while !p.is_punct("{") {
        p.error_on_eos()?;
        p.next()?;
    }
    p.skip_group()?;
    Ok(p.spelling(start).into_owned())
}
