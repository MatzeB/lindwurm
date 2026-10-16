//! Parse LLVM text into module-owned values with linked operands.
//! [`syntax`] retains the older source-preserving reader for migration.
mod constants;
mod module;
use crate::llvm_ir::syntax::{
    BasicBlock, Function, Global, GlobalKind, Instruction, Item, Module, Parameter, TypeDefinition,
    ValueRef,
};
use crate::llvm_ir::{Opcode, Type, parse_type};
use constants::parse_constant;

/// Source-retaining parser for callers awaiting migration to linked LLVM IR.
pub mod syntax {
    pub use super::constants::{constant_type, parse_constant};
    pub use super::parse_syntax_module as parse;
}
pub use module::{parse_module, parse_module as parse, parse_module_unverified};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParseError {
    pub line: usize,
    pub message: String,
}
impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "line {}: {}", self.line, self.message)
    }
}
impl std::error::Error for ParseError {}

fn error(line: usize, message: impl Into<String>) -> ParseError {
    ParseError {
        line,
        message: message.into(),
    }
}

/// Parse a module. Comments and blank lines are discarded; all declarations
/// and instructions retain their original significant spelling.
pub fn parse_syntax_module(input: &str) -> Result<Module, ParseError> {
    let lines: Vec<&str> = input.lines().collect();
    let mut module = Module::new();
    let mut i = 0;
    let mut next_global_number = 0u64;
    while i < lines.len() {
        let line_no = i + 1;
        if let Some(id) = lines[i].trim_start().strip_prefix("; ModuleID =") {
            module.module_id = Some(id.trim().to_string());
            i += 1;
            continue;
        }
        let line = strip_comment(lines[i]).trim();
        if line.is_empty() {
            i += 1;
            continue;
        }
        if starts_word(line, "define")
            || starts_word(line, "declare")
            || line.starts_with("define<")
            || line.starts_with("declare<")
        {
            let declaration = starts_word(line, "declare") || line.starts_with("declare<");
            let mut header = line.to_string();
            i += 1;
            while if declaration {
                !declaration_complete(&header)
            } else {
                !header_has_body_start(&header) && split_inline_function(&header).is_none()
            } {
                if i >= lines.len() {
                    break;
                }
                let next = strip_comment(lines[i]).trim();
                if !next.is_empty() {
                    header.push(' ');
                    header.push_str(next);
                }
                i += 1;
            }
            let inline = if declaration {
                None
            } else {
                split_inline_function(&header)
            };
            if !declaration && !header_has_body_start(&header) && inline.is_none() {
                return Err(error(line_no, "unterminated function header"));
            }
            let inline =
                inline.map(|(header_text, body)| (header_text.to_string(), body.to_string()));
            let inline_instruction = inline.map(|(header_text, body)| {
                header = header_text;
                body
            });
            let mut function = parse_function_header(&header, declaration, line_no)?;
            if let Ok(number) = function.name.parse::<u64>() {
                next_global_number = next_global_number.max(number.saturating_add(1));
            }
            if !declaration {
                if let Some(body) = inline_instruction {
                    let instructions = if body.is_empty() {
                        Vec::new()
                    } else {
                        vec![parse_instruction(&body, line_no)?]
                    };
                    function.blocks.push(BasicBlock {
                        label: None,
                        label_text: None,
                        instructions,
                    });
                    function.trailer = "}".into();
                    module.items.push(Item::Function(function));
                    continue;
                }
                let mut current = BasicBlock {
                    label: None,
                    label_text: None,
                    instructions: Vec::new(),
                };
                let mut finished = false;
                while i < lines.len() {
                    let body_line_no = i + 1;
                    let source = strip_comment(lines[i]);
                    let trimmed = source.trim();
                    i += 1;
                    if trimmed.is_empty() {
                        continue;
                    }
                    if trimmed == "}" {
                        if current.label.is_some() || !current.instructions.is_empty() {
                            function.blocks.push(current);
                        }
                        function.trailer = "}".into();
                        finished = true;
                        break;
                    }
                    if trimmed.ends_with('}') && delimiter_depth(trimmed) == -1 {
                        let instruction = trimmed[..trimmed.len() - 1].trim_end();
                        if !instruction.is_empty() {
                            current
                                .instructions
                                .push(parse_instruction(instruction, body_line_no)?);
                        }
                        if current.label.is_some() || !current.instructions.is_empty() {
                            function.blocks.push(current);
                        }
                        function.trailer = "}".into();
                        finished = true;
                        break;
                    }
                    if let Some(label) = parse_label(trimmed) {
                        if current.label.is_some() || !current.instructions.is_empty() {
                            function.blocks.push(current);
                        }
                        current = BasicBlock {
                            label: Some(label),
                            label_text: Some(trimmed.to_string()),
                            instructions: Vec::new(),
                        };
                        continue;
                    }
                    let mut text = trimmed.to_string();
                    while (delimiter_depth(&text) > 0 || text.trim_end().ends_with(','))
                        && i < lines.len()
                    {
                        let next = if quote_open(&text) {
                            lines[i]
                        } else {
                            strip_comment(lines[i]).trim()
                        };
                        if !next.is_empty() {
                            text.push('\n');
                            text.push_str(next);
                        }
                        i += 1;
                    }
                    if delimiter_depth(&text) != 0 {
                        return Err(error(body_line_no, "unclosed instruction delimiter"));
                    }
                    let opcode = parse_instruction(&text, body_line_no)?.opcode;
                    if text.contains(" asm") && !has_unquoted_open_paren(&text) {
                        while i < lines.len() && !has_unquoted_open_paren(&text) {
                            let next = if quote_open(&text) {
                                lines[i]
                            } else {
                                strip_comment(lines[i]).trim()
                            };
                            text.push('\n');
                            text.push_str(next);
                            i += 1;
                        }
                    }
                    if matches!(opcode, Opcode::Invoke | Opcode::CallBr) {
                        while i < lines.len()
                            && (!text.contains("to label ")
                                || (opcode == Opcode::Invoke && !text.contains("unwind label "))
                                || (opcode == Opcode::CallBr && !text.contains(']')))
                        {
                            let next = strip_comment(lines[i]).trim();
                            i += 1;
                            if !next.is_empty() {
                                text.push('\n');
                                text.push_str(next);
                            }
                        }
                    } else if opcode == Opcode::LandingPad {
                        while i < lines.len() {
                            let next = strip_comment(lines[i]).trim();
                            if next.is_empty() {
                                i += 1;
                                continue;
                            }
                            if !(starts_word(next, "catch")
                                || starts_word(next, "filter")
                                || next == "cleanup")
                            {
                                break;
                            }
                            text.push('\n');
                            text.push_str(next);
                            i += 1;
                        }
                    }
                    current
                        .instructions
                        .push(parse_instruction(&text, body_line_no)?);
                }
                if !finished {
                    return Err(error(line_no, "unterminated function body"));
                }
            }
            module.items.push(Item::Function(function));
            continue;
        }
        let mut text = line.to_string();
        i += 1;
        while (delimiter_depth(&text) > 0
            || text.trim_end().ends_with(',')
            || text.trim_end().ends_with('='))
            && i < lines.len()
        {
            let next = if quote_open(&text) {
                lines[i]
            } else {
                strip_comment(lines[i]).trim()
            };
            if !next.is_empty() {
                text.push('\n');
                text.push_str(next);
            }
            i += 1;
        }
        if delimiter_depth(&text) != 0 {
            return Err(error(line_no, "unclosed module delimiter"));
        }
        if text.starts_with('@')
            && let Ok(global) = parse_global(&text, line_no)
            && global.initializer.is_none()
            && matches!(
                global.value_type,
                Some(Type::Array { .. } | Type::Struct { .. } | Type::Vector { .. })
            )
        {
            let mut next = i;
            while next < lines.len() && strip_comment(lines[next]).trim().is_empty() {
                next += 1;
            }
            if next < lines.len() {
                let continuation = strip_comment(lines[next]).trim();
                if continuation.starts_with('[')
                    || continuation.starts_with('{')
                    || continuation.starts_with('<')
                {
                    text.push('\n');
                    text.push_str(continuation);
                    i = next + 1;
                    while (delimiter_depth(&text) > 0 || text.trim_end().ends_with(','))
                        && i < lines.len()
                    {
                        let continuation = if quote_open(&text) {
                            lines[i]
                        } else {
                            strip_comment(lines[i]).trim()
                        };
                        if !continuation.is_empty() {
                            text.push('\n');
                            text.push_str(continuation);
                        }
                        i += 1;
                    }
                }
            }
        }
        if let Some(value) = directive_value(&text, "source_filename") {
            module.source_filename = Some(value);
            module.items.push(Item::Directive(text));
        } else if let Some(value) = directive_value(&text, "target triple") {
            module.target_triple = Some(value);
            module.items.push(Item::Directive(text));
        } else if let Some(value) = directive_value(&text, "target datalayout") {
            module.data_layout = Some(value);
            module.items.push(Item::Directive(text));
        } else if text.starts_with("module asm ") {
            module.items.push(Item::ModuleAsm(text));
        } else if text.starts_with("attributes #") {
            module.items.push(Item::AttributeGroup(text));
        } else if text.starts_with("uselistorder") {
            module.items.push(Item::UseListOrder(text));
        } else if text.starts_with('^') {
            module.items.push(Item::Summary(text));
        } else if text.starts_with('!') {
            module.items.push(Item::Metadata(text));
        } else if text.starts_with('$') {
            module.items.push(Item::Comdat(text));
        } else if text.starts_with('%')
            && text
                .split_once('=')
                .is_some_and(|(_, rest)| starts_word(rest.trim_start(), "type"))
        {
            module
                .items
                .push(Item::TypeDefinition(parse_type_definition(&text, line_no)?));
        } else if text.starts_with('@') {
            let global = parse_global(&text, line_no)?;
            if let Ok(number) = global.name.parse::<u64>() {
                next_global_number = next_global_number.max(number.saturating_add(1));
            }
            module.items.push(Item::Global(global));
        } else if starts_word(&text, "global") || starts_word(&text, "constant") {
            let synthetic = format!("@{next_global_number} = {text}");
            let mut global = parse_global(&synthetic, line_no)?;
            global.text = text;
            next_global_number += 1;
            module.items.push(Item::Global(global));
        } else {
            module.items.push(Item::Other(text));
        }
    }
    resolve_named_result_types(&mut module);
    Ok(module)
}

fn resolve_named_result_types(module: &mut Module) {
    let types: std::collections::BTreeMap<_, _> = module
        .items
        .iter()
        .filter_map(|item| {
            if let Item::TypeDefinition(def) = item {
                def.body
                    .as_ref()
                    .map(|body| (def.name.clone(), body.clone()))
            } else {
                None
            }
        })
        .collect();
    for item in &mut module.items {
        let Item::Function(function) = item else {
            continue;
        };
        for block in &mut function.blocks {
            for instruction in &mut block.instructions {
                if instruction.opcode != Opcode::ExtractElement || instruction.result_type.is_some()
                {
                    continue;
                }
                let Some(start) = instruction.text.find("extractelement") else {
                    continue;
                };
                let after = &instruction.text[start + "extractelement".len()..];
                if let Ok((Type::Named(name), _)) = parse_type(after)
                    && let Some(Type::Vector { element, .. }) = types.get(&name)
                {
                    instruction.result_type = Some(element.as_ref().clone());
                }
            }
        }
    }
}

fn directive_value(text: &str, prefix: &str) -> Option<String> {
    text.strip_prefix(prefix)?
        .trim_start()
        .strip_prefix('=')?
        .trim()
        .strip_prefix('"')?
        .strip_suffix('"')
        .map(str::to_string)
}

fn starts_word(text: &str, word: &str) -> bool {
    text.strip_prefix(word)
        .is_some_and(|tail| tail.starts_with(char::is_whitespace))
}

/// Remove an LLVM `;` comment, including `;` inside quoted strings correctly.
fn strip_comment(line: &str) -> &str {
    let bytes = line.as_bytes();
    let mut quote = false;
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b';' if !quote => return &line[..i],
            _ => {}
        }
        i += 1;
    }
    line
}

fn delimiter_depth(text: &str) -> i32 {
    let mut depth = 0;
    let mut quote = false;
    let bytes = text.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b'(' | b'[' | b'{' | b'<' if !quote => depth += 1,
            b')' | b']' | b'}' | b'>' if !quote => depth -= 1,
            _ => {}
        }
        i += 1;
    }
    depth
}

fn quote_open(text: &str) -> bool {
    let mut open = false;
    for byte in text.bytes() {
        if byte == b'"' {
            open = !open;
        }
    }
    open
}

fn has_unquoted_open_paren(text: &str) -> bool {
    let mut open = false;
    for byte in text.bytes() {
        if byte == b'"' {
            open = !open;
            continue;
        }
        if byte == b'(' && !open {
            return true;
        }
    }
    false
}

fn header_has_body_start(header: &str) -> bool {
    header.trim_end().ends_with('{') && delimiter_depth(header) == 1
}

fn declaration_complete(header: &str) -> bool {
    let Some(at) = find_sigil(header, b'@', 0) else {
        return false;
    };
    let Some((_, end)) = sigil_name(header, at) else {
        return false;
    };
    let Some(open) = header[end..].find('(').map(|offset| end + offset) else {
        return false;
    };
    closing_delimiter(header, open, b'(', b')').is_some() && delimiter_depth(header) == 0
}

fn split_inline_function(header: &str) -> Option<(&str, &str)> {
    let at = find_sigil(header, b'@', 0)?;
    let (_, end) = sigil_name(header, at)?;
    let open_paren = end + header[end..].find('(')?;
    let close_paren = closing_delimiter(header, open_paren, b'(', b')')?;
    let open = close_paren + 1 + header[close_paren + 1..].find('{')?;
    let close = header.rfind('}')?;
    if close <= open || !header[close + 1..].trim().is_empty() {
        return None;
    }
    Some((&header[..open + 1], header[open + 1..close].trim()))
}

fn parse_type_definition(text: &str, line: usize) -> Result<TypeDefinition, ParseError> {
    let (Type::Named(name), end) = parse_type(text).map_err(|err| error(line, err.to_string()))?
    else {
        return Err(error(line, "expected type name"));
    };
    let rest = text[end..]
        .trim_start()
        .strip_prefix('=')
        .ok_or_else(|| error(line, "expected type definition"))?;
    let rest = rest
        .trim_start()
        .strip_prefix("type")
        .ok_or_else(|| error(line, "expected type definition"))?
        .trim_start();
    let body = if rest.trim() == "opaque" {
        None
    } else {
        let (ty, consumed) = parse_type(rest).map_err(|e| error(line, e.to_string()))?;
        if !rest[consumed..].trim().is_empty() {
            return Err(error(line, "unexpected text after type"));
        }
        Some(ty)
    };
    Ok(TypeDefinition {
        name,
        body,
        text: text.to_string(),
    })
}

fn parse_global(text: &str, line: usize) -> Result<Global, ParseError> {
    let (name, end) = sigil_name(text, 0).ok_or_else(|| error(line, "expected global name"))?;
    let rest = text[end..]
        .trim_start()
        .strip_prefix('=')
        .ok_or_else(|| error(line, "expected = after global name"))?;
    let kind = if find_word(rest, "alias").is_some() {
        GlobalKind::Alias
    } else if find_word(rest, "ifunc").is_some() {
        GlobalKind::IFunc
    } else if find_word(rest, "constant").is_some() {
        GlobalKind::Constant
    } else {
        GlobalKind::Variable
    };
    let keyword = match kind {
        GlobalKind::Alias => "alias",
        GlobalKind::IFunc => "ifunc",
        GlobalKind::Constant => "constant",
        GlobalKind::Variable => "global",
    };
    let mut value_type = None;
    let mut initializer = None;
    if let Some(p) = find_word(rest, keyword) {
        let after_keyword = &rest[p + keyword.len()..];
        if let Ok((ty, consumed)) = parse_type(after_keyword) {
            if matches!(kind, GlobalKind::Variable | GlobalKind::Constant) {
                let value_text = split_top_level(after_keyword[consumed..].trim(), ',')[0].trim();
                if !value_text.is_empty() {
                    let parsed = parse_constant(&ty, value_text).or_else(|_| {
                        let first = value_text.split_whitespace().next().unwrap_or("");
                        parse_constant(&ty, first)
                    });
                    initializer =
                        Some(
                            parsed.unwrap_or_else(|_| crate::llvm_ir::syntax::Constant::Other {
                                ty: ty.clone(),
                                text: value_text.to_string(),
                            }),
                        );
                }
            }
            value_type = Some(ty);
        }
    }
    Ok(Global {
        name,
        kind,
        value_type,
        initializer,
        text: text.to_string(),
    })
}

fn find_word(text: &str, word: &str) -> Option<usize> {
    text.match_indices(word).find_map(|(i, _)| {
        let before = if i == 0 {
            None
        } else {
            text.as_bytes().get(i - 1).copied()
        };
        let after = text.as_bytes().get(i + word.len()).copied();
        let boundary = |c: Option<u8>| c.is_none_or(|b| !(b.is_ascii_alphanumeric() || b == b'_'));
        (boundary(before) && boundary(after)).then_some(i)
    })
}

fn parse_function_header(
    header: &str,
    declaration: bool,
    line: usize,
) -> Result<Function, ParseError> {
    let at = find_sigil(header, b'@', 0).ok_or_else(|| error(line, "function has no name"))?;
    let (name, end) = sigil_name(header, at).ok_or_else(|| error(line, "invalid function name"))?;
    let prefix = &header[..at];
    let mut return_type = None;
    let mut starts: Vec<usize> = prefix
        .char_indices()
        .filter(|(i, c)| *i == 0 || c.is_whitespace())
        .map(|(i, _)| i)
        .collect();
    if prefix.starts_with("define<") {
        starts.push(6);
    }
    if prefix.starts_with("declare<") {
        starts.push(7);
    }
    for start in starts {
        let candidate = prefix[start..].trim_start();
        if let Ok((ty, consumed)) = parse_type(candidate)
            && candidate[consumed..].trim().is_empty()
        {
            return_type = Some(ty);
        }
    }
    let return_type = return_type.ok_or_else(|| error(line, "function has no return type"))?;
    let tail = &header[end..];
    let open = tail
        .find('(')
        .ok_or_else(|| error(line, "function has no parameter list"))?;
    let close = closing_delimiter(tail, open, b'(', b')')
        .ok_or_else(|| error(line, "unclosed parameter list"))?;
    let mut parameters = Vec::new();
    let mut variadic = false;
    for field in split_top_level(&tail[open + 1..close], ',') {
        let field = field.trim();
        if field.is_empty() {
            continue;
        }
        if field == "..." {
            variadic = true;
            continue;
        }
        let (ty, consumed) =
            parse_type(field).map_err(|e| error(line, format!("parameter: {e}")))?;
        let name = field[consumed..]
            .rmatch_indices('%')
            .find_map(|(offset, _)| {
                let (name, end) = sigil_name(field, consumed + offset)?;
                field[end..].trim().is_empty().then_some(name)
            });
        parameters.push(Parameter {
            name,
            ty,
            text: field.to_string(),
        });
    }
    Ok(Function {
        name,
        return_type,
        parameters,
        variadic,
        declaration,
        header: header.to_string(),
        blocks: Vec::new(),
        trailer: String::new(),
    })
}

fn parse_label(text: &str) -> Option<String> {
    let label = text.strip_suffix(':')?.trim();
    if label.is_empty() {
        return None;
    }
    let label = label.strip_prefix('%').unwrap_or(label);
    if label.starts_with('"') && label.ends_with('"') {
        return Some(label[1..label.len() - 1].to_string());
    }
    if label.contains(char::is_whitespace) {
        return None;
    }
    Some(label.to_string())
}

pub(crate) fn parse_instruction(text: &str, line: usize) -> Result<Instruction, ParseError> {
    let first = text.lines().next().unwrap_or("");
    let (result, rest) = if first.starts_with('%') {
        let (name, end) = sigil_name(first, 0).ok_or_else(|| error(line, "invalid result name"))?;
        let after = first[end..].trim_start();
        if let Some(after) = after.strip_prefix('=') {
            (Some(name), after.trim_start())
        } else {
            (None, first)
        }
    } else {
        (None, first)
    };
    let rest = rest.trim_start();
    let mut words = rest.split_whitespace();
    let mut opcode = words
        .next()
        .ok_or_else(|| error(line, "empty instruction"))?;
    while matches!(opcode, "tail" | "musttail" | "notail") {
        opcode = words
            .next()
            .ok_or_else(|| error(line, "missing call opcode"))?;
    }
    let opcode = Opcode::from(opcode);
    let terminator = opcode.is_terminator();
    let mut references = Vec::new();
    let mut offset = 0;
    while let Some(at) = find_next_sigil(text, offset) {
        if let Some((name, end)) = sigil_name(text, at) {
            if !(result.as_deref() == Some(&name) && at == 0) {
                references.push(if text.as_bytes()[at] == b'@' {
                    ValueRef::Global(name)
                } else {
                    ValueRef::Local(name)
                });
            }
            offset = end;
        } else {
            offset = at + 1;
        }
    }
    let result_type = if result.is_some() {
        let body = &text[first.len() - rest.len()..];
        let opcode_start = body.find(opcode.as_str()).unwrap_or(0);
        instruction_result_type(&opcode, &body[opcode_start..])
    } else {
        None
    };
    let successors = if terminator {
        parse_successors(text)
    } else {
        Vec::new()
    };
    Ok(Instruction {
        result,
        opcode,
        result_type,
        references,
        successors,
        terminator,
        text: text.to_string(),
    })
}

fn parse_successors(text: &str) -> Vec<String> {
    let mut result = Vec::new();
    for (at, _) in text.match_indices("label") {
        if at > 0 && text.as_bytes()[at - 1].is_ascii_alphanumeric() {
            continue;
        }
        let after = &text[at + 5..];
        if !after.starts_with(char::is_whitespace) {
            continue;
        }
        let spaces = after.len() - after.trim_start().len();
        if let Some((name, _)) = sigil_name(text, at + 5 + spaces) {
            result.push(name);
        }
    }
    result
}

fn instruction_result_type(opcode: &Opcode, rest: &str) -> Option<Type> {
    if matches!(
        opcode,
        Opcode::CleanupPad | Opcode::CatchPad | Opcode::CatchSwitch
    ) {
        return Some(Type::Token);
    }
    let after = rest.strip_prefix(opcode.as_str())?.trim_start();
    if matches!(
        opcode,
        Opcode::Trunc
            | Opcode::ZExt
            | Opcode::SExt
            | Opcode::FPTrunc
            | Opcode::FPExt
            | Opcode::FPToUI
            | Opcode::FPToSI
            | Opcode::UIToFP
            | Opcode::SIToFP
            | Opcode::PtrToInt
            | Opcode::IntToPtr
            | Opcode::BitCast
            | Opcode::AddrSpaceCast
            | Opcode::PtrToAddr
    ) {
        let to = after.rfind(" to ")?;
        return parse_type(&after[to + 4..]).ok().map(|(ty, _)| ty);
    }
    if *opcode == Opcode::Alloca {
        let address_space = find_word(after, "addrspace")
            .and_then(|p| after[p + 9..].trim_start().strip_prefix('('))
            .and_then(|s| s.split_once(')'))
            .and_then(|(n, _)| n.parse().ok())
            .unwrap_or(0);
        return Some(Type::Pointer { address_space });
    }
    if *opcode == Opcode::GetElementPtr {
        let fields = split_top_level(after, ',');
        return fields
            .get(1)
            .and_then(|field| parse_type(field).ok().map(|(ty, _)| ty));
    }
    if *opcode == Opcode::Select {
        let fields = split_top_level(after, ',');
        return fields
            .get(1)
            .and_then(|field| parse_type(field).ok().map(|(ty, _)| ty));
    }
    if *opcode == Opcode::ExtractElement {
        let (ty, _) = parse_type(after).ok()?;
        return match ty {
            Type::Vector { element, .. } => Some(*element),
            _ => None,
        };
    }
    if *opcode == Opcode::ShuffleVector {
        let fields = split_top_level(after, ',');
        let (left, _) = parse_type(fields.first()?).ok()?;
        let (mask, _) = parse_type(fields.get(2)?).ok()?;
        return match (left, mask) {
            (
                Type::Vector { element, .. },
                Type::Vector {
                    count, scalable, ..
                },
            ) => Some(Type::Vector {
                count,
                scalable,
                element,
            }),
            _ => None,
        };
    }
    for (i, _) in after
        .char_indices()
        .filter(|(i, c)| *i == 0 || c.is_whitespace() || *c == ',')
    {
        let candidate = after[i..].trim_start_matches([',', ' ', '\t']);
        if let Ok((ty, _)) = parse_type(candidate) {
            return Some(match (opcode, ty) {
                (
                    Opcode::ICmp | Opcode::FCmp,
                    Type::Vector {
                        count, scalable, ..
                    },
                ) => Type::Vector {
                    count,
                    scalable,
                    element: Box::new(Type::Integer(1)),
                },
                (Opcode::ICmp | Opcode::FCmp, _) => Type::Integer(1),
                (_, ty) => ty,
            });
        }
    }
    None
}

pub(crate) fn split_top_level(text: &str, separator: char) -> Vec<&str> {
    let mut result = Vec::new();
    let mut depth = 0i32;
    let mut quote = false;
    let mut begin = 0;
    for (i, ch) in text.char_indices() {
        if ch == '"' {
            quote = !quote;
            continue;
        }
        if quote {
            continue;
        }
        match ch {
            '(' | '[' | '{' | '<' => depth += 1,
            ')' | ']' | '}' | '>' => depth -= 1,
            _ if ch == separator && depth == 0 => {
                result.push(&text[begin..i]);
                begin = i + ch.len_utf8();
            }
            _ => {}
        }
    }
    result.push(&text[begin..]);
    result
}

fn closing_delimiter(text: &str, start: usize, open: u8, close: u8) -> Option<usize> {
    let mut depth = 0;
    let mut quote = false;
    for (i, b) in text.bytes().enumerate().skip(start) {
        if b == b'"' {
            quote = !quote;
        }
        if quote {
            continue;
        }
        if b == open {
            depth += 1;
        }
        if b == close {
            depth -= 1;
            if depth == 0 {
                return Some(i);
            }
        }
    }
    None
}

pub(crate) fn find_next_sigil(text: &str, from: usize) -> Option<usize> {
    let bytes = text.as_bytes();
    let mut quote = false;
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'"' => quote = !quote,
            b'%' | b'@' if !quote && i >= from => return Some(i),
            _ => {}
        }
        i += 1;
    }
    None
}
fn find_sigil(text: &str, sigil: u8, from: usize) -> Option<usize> {
    let mut offset = from;
    while let Some(at) = find_next_sigil(text, offset) {
        if text.as_bytes()[at] == sigil {
            return Some(at);
        }
        offset = at + 1;
    }
    None
}
pub(crate) fn sigil_name(text: &str, start: usize) -> Option<(String, usize)> {
    let bytes = text.as_bytes();
    if !matches!(bytes.get(start), Some(b'%' | b'@')) {
        return None;
    }
    let mut i = start + 1;
    if bytes.get(i) == Some(&b'"') {
        i += 1;
        let begin = i;
        while i < bytes.len() {
            if bytes[i] == b'"' {
                return Some((text[begin..i].to_string(), i + 1));
            }
            i += 1;
        }
        return None;
    }
    while i < bytes.len()
        && (bytes[i].is_ascii_alphanumeric() || matches!(bytes[i], b'_' | b'.' | b'$' | b'-'))
    {
        i += 1;
    }
    (i > start + 1).then(|| (text[start + 1..i].to_string(), i))
}
