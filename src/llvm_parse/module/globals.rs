//! The token front end for globals, aliases, ifuncs and function headers (Python
//! `_parse_global_definition`, `_parse_global`, `_parse_alias_or_ifunc`,
//! `_parse_function_header`), into the records the module is built from.
use super::front::{
    calling_convention, context_type, context_type_unprepared, eat_word, function_attributes,
    is_word, parameter_attributes, word,
};
use super::*;
use crate::llvm_ir::metadata_kinds::MetadataKind;
use crate::llvm_parse::parser::{PResult, Parser};
use crate::llvm_parse::scanner::Token;

/// A global's name: `@name` or `@N`.
pub(super) fn global_name(p: &mut Parser<'_>) -> PResult<ValueName> {
    let name = match &p.t {
        Token::Symbol(name) => ValueName::Named(name.to_vec()),
        Token::SymbolId(digits) => ValueName::Number(
            digits
                .parse()
                .map_err(|_| p.error(format!("Global number out of range: @{digits}")))?,
        ),
        _ => return Err(p.error(format!("Expected Symbol, got '{}'", p.t))),
    };
    p.next()?;
    Ok(name)
}

/// What linkage, `dso_local`, visibility, DLL storage, `thread_local` and `unnamed_addr` say
/// in front of a global, in Python's order.
#[derive(Default)]
struct Prefix {
    linkage: Option<Linkage>,
    dso_local: bool,
    visibility: Visibility,
    dll_storage: DllStorage,
    thread_local: Option<ThreadLocalMode>,
    unnamed_addr: UnnamedAddr,
}

fn linkage(p: &mut Parser<'_>) -> PResult<Option<Linkage>> {
    let Some(linkage) = word(p).and_then(|w| w.parse::<Linkage>().ok()) else {
        return Ok(None);
    };
    p.next()?;
    Ok(Some(linkage))
}

fn dso_local(p: &mut Parser<'_>) -> PResult<bool> {
    if eat_word(p, "dso_local")? {
        return Ok(true);
    }
    eat_word(p, "dso_preemptable")?;
    Ok(false)
}

fn visibility(p: &mut Parser<'_>) -> PResult<Visibility> {
    Ok(if eat_word(p, "default")? {
        Visibility::Default
    } else if eat_word(p, "hidden")? {
        Visibility::Hidden
    } else if eat_word(p, "protected")? {
        Visibility::Protected
    } else {
        Visibility::Default
    })
}

fn dll_storage(p: &mut Parser<'_>) -> PResult<DllStorage> {
    Ok(if eat_word(p, "dllimport")? {
        DllStorage::Import
    } else if eat_word(p, "dllexport")? {
        DllStorage::Export
    } else {
        DllStorage::default()
    })
}

fn thread_local(p: &mut Parser<'_>) -> PResult<Option<ThreadLocalMode>> {
    if !eat_word(p, "thread_local")? {
        return Ok(None);
    }
    if !p.eat_punct("(")? {
        return Ok(Some(ThreadLocalMode::GeneralDynamic));
    }
    let mode = match word(p) {
        Some("localdynamic") => ThreadLocalMode::LocalDynamic,
        Some("initialexec") => ThreadLocalMode::InitialExec,
        Some("localexec") => ThreadLocalMode::LocalExec,
        _ => {
            return Err(p.error(format!(
                "Expected localdynamic, initialexec or localexec, got '{}'",
                p.t
            )));
        }
    };
    p.next()?;
    p.expect(")")?;
    Ok(Some(mode))
}

fn unnamed_addr(p: &mut Parser<'_>) -> PResult<UnnamedAddr> {
    Ok(if eat_word(p, "unnamed_addr")? {
        UnnamedAddr::Global
    } else if eat_word(p, "local_unnamed_addr")? {
        UnnamedAddr::Local
    } else {
        UnnamedAddr::default()
    })
}

fn prefix(p: &mut Parser<'_>) -> PResult<Prefix> {
    Ok(Prefix {
        linkage: linkage(p)?,
        dso_local: dso_local(p)?,
        visibility: visibility(p)?,
        dll_storage: dll_storage(p)?,
        thread_local: thread_local(p)?,
        unnamed_addr: unnamed_addr(p)?,
    })
}

/// `"string"` behind a property word.
fn string(p: &mut Parser<'_>) -> PResult<Vec<u8>> {
    let Token::StringLiteral(value) = &p.t else {
        return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
    };
    let value = value.to_vec();
    p.next()?;
    Ok(value)
}

/// `comdat` or `comdat($name)`; without a name it is the global's.
fn comdat_reference(p: &mut Parser<'_>, name: &ValueName) -> PResult<ComdatName> {
    p.expect("comdat")?;
    if p.eat_punct("(")? {
        let Token::ComdatName(comdat) = &p.t else {
            return Err(p.error(format!("Expected ComdatName, got '{}'", p.t)));
        };
        let comdat = ComdatName::from(comdat.to_vec());
        p.next()?;
        p.expect(")")?;
        return Ok(comdat);
    }
    name.as_bytes()
        .filter(|bytes| !bytes.is_empty())
        .map(|bytes| ComdatName::from(bytes.to_vec()))
        .ok_or_else(|| p.error("Comdat cannot be unnamed"))
}

/// `!kind !node`: an attachment, its node as a spelling.
fn attachment(p: &mut Parser<'_>, graph: &mut Module) -> PResult<(MetadataKind, Vec<u8>)> {
    let Token::MetadataName(kind) = &p.t else {
        return Err(p.error(format!("Expected MetadataName, got '{}'", p.t)));
    };
    let kind = graph.metadata_kinds.register(kind);
    p.next()?;
    let start = p.start;
    p.skip_metadata()?;
    Ok((kind, p.spelling(start).into_owned()))
}

/// The number behind `align`: a power of two.
fn alignment(p: &mut Parser<'_>) -> PResult<u64> {
    let alignment = p.parse_unsigned("Alignment")?;
    if !alignment.is_power_of_two() {
        return Err(p.error("Alignment is not a power of two"));
    }
    if alignment > 1 << 32 {
        return Err(p.error("Huge alignments are not supported yet"));
    }
    Ok(alignment)
}

/// A global definition after `@name =`, or an alias or ifunc.
pub(super) enum GlobalDefinition {
    Variable(ParsedGlobal),
    Indirect(ParsedIndirectSymbol),
}

/// `@name = ...` (Python's `_parse_global_definition`).
pub(super) fn parse_global_definition(
    p: &mut Parser<'_>,
    graph: &mut Module,
) -> PResult<GlobalDefinition> {
    let name = global_name(p)?;
    p.expect("=")?;
    let prefix = prefix(p)?;
    if is_word(p, "alias") || is_word(p, "ifunc") {
        return parse_alias_or_ifunc(p, graph, name, prefix).map(GlobalDefinition::Indirect);
    }
    parse_global(p, graph, name, prefix).map(GlobalDefinition::Variable)
}

fn parse_global(
    p: &mut Parser<'_>,
    graph: &mut Module,
    name: ValueName,
    prefix: Prefix,
) -> PResult<ParsedGlobal> {
    let line = p.line;
    let explicit_linkage = prefix.linkage.is_some();
    let mut properties = GlobalProperties {
        linkage: prefix.linkage.unwrap_or_default(),
        dso_local: prefix.dso_local,
        visibility: prefix.visibility,
        dll_storage: prefix.dll_storage,
        thread_local: prefix.thread_local,
        unnamed_addr: prefix.unnamed_addr,
        ..GlobalProperties::default()
    };
    properties.address_space = p.maybe_parse_addrspace(0)?;
    properties.externally_initialized = eat_word(p, "externally_initialized")?;
    let constant = if eat_word(p, "constant")? {
        true
    } else if eat_word(p, "global")? {
        false
    } else {
        return Err(p.error(format!("Expected global or constant, got '{}'", p.t)));
    };
    let ty = context_type_unprepared(p, graph.types_mut())?;
    // A spelled out declaration linkage says there is no initializer.
    let declaration =
        explicit_linkage && matches!(properties.linkage, Linkage::External | Linkage::ExternWeak);
    let initializer = if declaration {
        None
    } else {
        Some(p.skip_value()?.into_owned())
    };
    let mut comdat = None;
    let mut alignment_value = None;
    let mut metadata = Vec::new();
    while p.eat_punct(",")? {
        if eat_word(p, "section")? {
            properties.section = Some(string(p)?);
        } else if eat_word(p, "partition")? {
            properties.partition = Some(string(p)?);
        } else if eat_word(p, "align")? {
            let value = p.parse_unsigned("Alignment")?;
            if !crate::llvm_ir::valid_alignment(value) {
                return Err(p.error("invalid memory alignment"));
            }
            alignment_value = Some(value);
        } else if eat_word(p, "code_model")? {
            let value = string(p)?;
            properties.code_model = Some(
                std::str::from_utf8(&value)
                    .ok()
                    .and_then(|value| value.parse().ok())
                    .ok_or_else(|| {
                        let literal = crate::llvm_parse::scanner::Token::StringLiteral(
                            std::borrow::Cow::Borrowed(&value),
                        );
                        p.error(format!("Invalid code model {literal}"))
                    })?,
            );
        } else if is_word(p, "comdat") {
            comdat = Some(comdat_reference(p, &name)?);
        } else if let Token::MetadataName(_) = p.t {
            metadata.push(attachment(p, graph)?);
        } else {
            let flag = match word(p) {
                Some("no_sanitize_address") => GlobalSanitizer::NoAddress,
                Some("no_sanitize_hwaddress") => GlobalSanitizer::NoHardwareAddress,
                Some("sanitize_memtag") => GlobalSanitizer::MemoryTag,
                Some("sanitize_address_dyninit") => GlobalSanitizer::AddressDynamicInit,
                _ => return Err(p.error(format!("Unknown global variable property '{}'", p.t))),
            };
            p.next()?;
            if !properties.sanitizers.contains(&flag) {
                properties.sanitizers.push(flag);
            }
        }
    }
    let mut attribute_groups = Vec::new();
    let attributes = function_attributes(p, graph.types_mut(), &mut attribute_groups, false)?;
    let _ = line;
    Ok(ParsedGlobal {
        name,
        ty,
        constant,
        initializer,
        alignment: alignment_value,
        properties,
        comdat,
        metadata,
        attribute_groups,
        attributes,
    })
}

/// `alias <type>, <aliasee>` or `ifunc <type>, <resolver>`, and the target's type.
fn parse_alias_or_ifunc(
    p: &mut Parser<'_>,
    graph: &mut Module,
    name: ValueName,
    prefix: Prefix,
) -> PResult<ParsedIndirectSymbol> {
    let line = p.line;
    let kind = if eat_word(p, "alias")? {
        IndirectSymbolKind::Alias
    } else {
        p.expect("ifunc")?;
        IndirectSymbolKind::IFunc
    };
    let mut properties = IndirectSymbolProperties {
        linkage: prefix.linkage.unwrap_or_default(),
        dso_local: prefix.dso_local,
        visibility: prefix.visibility,
        dll_storage: prefix.dll_storage,
        thread_local: prefix.thread_local,
        unnamed_addr: prefix.unnamed_addr,
        ..IndirectSymbolProperties::default()
    };
    // Read the source type before pointer upgrading: pre-3.8 aliases spell the aliasee's type
    // as the pointee of their single typed target operand.
    let type_line = p.line;
    let source_type = p.parse_source_type(graph.types_mut())?;
    graph
        .ty(source_type)
        .validate(graph.types())
        .map_err(|err| error(type_line, err.to_string()))?;
    let spaces = p.spaces;
    let (value_type, target_type, target) = if !p.is_punct(",") {
        let &Type::TypedPointer {
            pointee,
            address_space,
        } = graph.ty(source_type)
        else {
            return Err(p.error("legacy alias target requires a typed pointer"));
        };
        if kind != IndirectSymbolKind::Alias {
            return Err(p.error("missing indirect symbol target"));
        }
        let pointee = Type::into_opaque_pointers(graph.types_mut(), pointee);
        let value_type = graph
            .prepare_parsed_type(pointee)
            .map_err(|err| error(line, format!("{err:?}")))?;
        let target = p.skip_value()?.into_owned();
        let target_type = graph.intern(Type::Pointer { address_space });
        (value_type, target_type, target)
    } else {
        p.expect(",")?;
        let source_type = Type::into_opaque_pointers(graph.types_mut(), source_type);
        let value_type = graph
            .prepare_parsed_type(source_type)
            .map_err(|err| error(line, format!("{err:?}")))?;
        let opcode = word(p).and_then(Opcode::from_keyword);
        let (target_type, target) = match opcode {
            Some(Opcode::BitCast | Opcode::AddrSpaceCast | Opcode::IntToPtr) => {
                let start = p.start;
                p.skip_value()?;
                let target = p.spelling(start).into_owned();
                let keyword_end = target
                    .iter()
                    .position(|&ch| ch.is_ascii_whitespace() || ch == b'(')
                    .unwrap_or(target.len());
                let (_, ty) = parse_constant_cast_parts(
                    graph.types_mut(),
                    target[keyword_end..].trim_ascii_start(),
                    line,
                    spaces,
                )?;

                (ty, target)
            }
            Some(Opcode::GetElementPtr) => {
                let target = p.skip_value()?.into_owned();
                let (_, operands) =
                    parse_gep_constant_parts(graph.types_mut(), &target, line, spaces)?;
                let ty = operands[0].0;
                if operands
                    .iter()
                    .any(|(ty, _)| matches!(graph.ty(*ty), Type::Vector { .. }))
                {
                    return Err(p.error("indirect symbol target must have scalar pointer type"));
                }
                (ty, target)
            }
            _ => {
                let ty = context_type(p, graph)?;
                (ty, p.skip_value()?.into_owned())
            }
        };
        (value_type, target_type, target)
    };
    if !matches!(graph.ty(target_type), Type::Pointer { .. }) {
        return Err(p.error("indirect symbol target must have pointer type"));
    }
    let mut metadata = Vec::new();
    while p.eat_punct(",")? {
        if eat_word(p, "partition")? {
            properties.partition = Some(string(p)?);
        } else if let Token::MetadataName(_) = p.t {
            metadata.push(attachment(p, graph)?);
        } else {
            let kind = if kind == IndirectSymbolKind::Alias {
                "alias"
            } else {
                "ifunc"
            };
            return Err(p.error(format!("Unknown {kind} property '{}'", p.t)));
        }
    }
    Ok(ParsedIndirectSymbol {
        name,
        kind,
        value_type,
        target_type,
        target,
        properties,
        metadata,
    })
}

/// `define` or `declare` and the header up to the body (Python's `_parse_function_header`).
pub(super) fn parse_function_header(
    p: &mut Parser<'_>,
    graph: &mut Module,
) -> PResult<ParsedHeader> {
    let declaration = if eat_word(p, "declare")? {
        true
    } else {
        p.expect("define")?;
        false
    };
    let mut metadata = Vec::new();
    // A declaration takes its metadata attachments in front, a definition behind the header.
    if declaration {
        while let Token::MetadataName(_) = p.t {
            metadata.push(attachment(p, graph)?);
        }
    }
    let mut properties = FunctionProperties {
        address_space: graph.data_layout().program_address_space(),
        ..FunctionProperties::default()
    };
    if let Some(linkage) = linkage(p)? {
        properties.linkage = linkage;
    }
    properties.dso_local = dso_local(p)?;
    properties.visibility = visibility(p)?;
    properties.dll_storage = dll_storage(p)?;
    let calling_convention = calling_convention(p)?;
    let return_attributes = parameter_attributes(p, graph.types_mut())?;
    let return_type = context_type(p, graph)?;
    let name = global_name(p)?;
    // `(type [attributes] [%name], ...)`
    p.expect("(")?;
    let mut parameters: Vec<(TypeRef, Option<ValueName>, Vec<Attribute>)> = Vec::new();
    let mut variadic = false;
    if !p.eat_punct(")")? {
        loop {
            p.error_on_eos()?;
            if p.eat_punct("...")? {
                variadic = true;
                p.expect(")")?;
                break;
            }
            let ty = context_type(p, graph)?;
            let attributes = parameter_attributes(p, graph.types_mut())?;
            let parameter = match &p.t {
                Token::ValueName(name) => {
                    let name = ValueName::Named(name.to_vec());
                    p.next()?;
                    Some(name)
                }
                Token::ValueId(digits) => {
                    let name = ValueName::Number(
                        digits
                            .parse()
                            .map_err(|_| p.error("invalid parameter name"))?,
                    );
                    p.next()?;
                    Some(name)
                }
                _ => None,
            };
            parameters.push((ty, parameter, attributes));
            if p.eat_punct(")")? {
                break;
            }
            p.expect(",")?;
        }
    }
    properties.unnamed_addr = unnamed_addr(p)?;
    if is_word(p, "addrspace") {
        properties.address_space = p.maybe_parse_addrspace(properties.address_space)?;
    }
    let mut attributes = Vec::new();
    let mut attribute_groups = Vec::new();
    loop {
        attributes.extend(function_attributes(
            p,
            graph.types_mut(),
            &mut attribute_groups,
            true,
        )?);
        // `align N` may also stand between the attributes.
        if !eat_word(p, "align")? {
            break;
        }
        properties.alignment = Some(alignment(p)?);
    }
    if eat_word(p, "section")? {
        properties.section = Some(string(p)?);
    }
    if eat_word(p, "partition")? {
        properties.partition = Some(string(p)?);
    }
    let mut comdat = None;
    if is_word(p, "comdat") {
        comdat = Some(comdat_reference(p, &name)?);
    }
    if eat_word(p, "align")? {
        properties.alignment = Some(alignment(p)?);
    }
    if eat_word(p, "prefalign")? {
        // As LLParser's parseOptionalPrefAlignment(): a power of two in parentheses.
        p.expect("(")?;
        properties.preferred_alignment = Some(alignment(p)?);
        p.expect(")")?;
    }
    if eat_word(p, "gc")? {
        properties.gc = Some(string(p)?);
    }
    let mut data = Vec::new();
    for (keyword, kind) in [
        ("prefix", FunctionDataKind::Prefix),
        ("prologue", FunctionDataKind::Prologue),
        ("personality", FunctionDataKind::Personality),
    ] {
        if eat_word(p, keyword)? {
            let ty = context_type(p, graph)?;
            let value = p.skip_value()?.into_owned();
            data.push((kind, ty, value));
        }
    }
    if !declaration {
        while let Token::MetadataName(_) = p.t {
            metadata.push(attachment(p, graph)?);
        }
    }
    // LLVM supplies intrinsic parameter contracts even when the declaration omits them. Keep
    // the native graph explicit, so ordinary attribute queries, verification and checked call
    // editing all see the same facts.
    if declaration
        && !crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get)
        && let Some(facts) = name.as_str().and_then(IntrinsicImmediateParameters::lookup)
    {
        for (index, (_, _, attributes)) in parameters.iter_mut().enumerate() {
            if facts.requires_immediate(index) {
                *attributes = vec![Attribute::Flag(AttributeKind::ImmArg)];
            }
        }
    }
    Ok(ParsedHeader {
        name,
        return_type,
        parameters,
        variadic,
        declaration,
        calling_convention,
        properties,
        comdat,
        data,
        metadata,
        attributes,
        return_attributes,
        attribute_groups,
    })
}
