//! The token front end of the module reader: instructions (Python `parser.py`,
//! `_parse_operation` and the parsers of the operations), read into the records the module
//! is built from ([`ParsedInstruction`]). Operand values stay spellings, which the module
//! resolves once every global exists.
use super::*;
use crate::llvm_parse::parser::{PResult, Parser};
use crate::llvm_parse::scanner::Token;
use smallvec::smallvec;

/// Whether the token under the cursor is the word `word`, a keyword or not.
pub(super) fn is_word(p: &Parser<'_>, word: &str) -> bool {
    matches!(p.t, Token::Keyword(w) | Token::Identifier(w) if w == word)
}

/// Step over the word `word` if it is under the cursor.
pub(super) fn eat_word(p: &mut Parser<'_>, word: &str) -> PResult<bool> {
    if is_word(p, word) {
        p.next()?;
        return Ok(true);
    }
    Ok(false)
}

/// The word under the cursor, if it is one.
pub(super) fn word<'a>(p: &Parser<'a>) -> Option<&'a str> {
    match p.t {
        Token::Keyword(w) | Token::Identifier(w) => Some(w),
        _ => None,
    }
}

/// A type as the module reads it: validated, opaque, and with its names bound
/// (`parse_context_type`).
pub(super) fn context_type(p: &mut Parser<'_>, graph: &mut Module) -> PResult<TypeRef> {
    let line = p.line;
    let ty = p.parse_source_type(graph.types_mut())?;
    graph
        .ty(ty)
        .validate(graph.types())
        .map_err(|err| error(line, err.to_string()))?;
    let ty = Type::into_opaque_pointers(graph.types_mut(), ty);
    graph
        .prepare_checked_type(ty)
        .map_err(|err| error(line, format!("{err:?}")))
}

/// A type and a value's spelling (`context_typed_value`).
pub(super) fn typed_value<'a>(p: &mut Parser<'a>, graph: &mut Module) -> PResult<TypedOperand<'a>> {
    let ty = context_type(p, graph)?;
    let value = p.skip_value()?;
    Ok((ty, value))
}

/// The value of an operand of type `metadata`: a metadata node, or a typed value wrapped as
/// metadata (Python's `_parse_metadata_operand`).
pub(super) fn metadata_operand<'a>(
    p: &mut Parser<'a>,
    types: &mut TypeTable,
) -> PResult<Spelling<'a>> {
    let start = p.start;
    if matches!(
        p.t,
        Token::Punct("!") | Token::MetadataName(_) | Token::Keyword("distinct")
    ) {
        p.skip_metadata()?;
    } else {
        p.parse_source_type(types)?;
        p.skip_value()?;
    }
    Ok(p.spelling(start))
}

/// A `%name` or `%N` being defined.
pub(super) fn defined_name(p: &mut Parser<'_>) -> PResult<Option<ValueName>> {
    let name = match &p.t {
        Token::ValueName(name) => ValueName::Named(name.to_vec()),
        Token::ValueId(digits) => ValueName::Number(
            digits
                .parse()
                .map_err(|_| p.error(format!("Value number out of range: %{digits}")))?,
        ),
        _ => return Ok(None),
    };
    p.next()?;
    Ok(Some(name))
}

fn integer_flags(p: &mut Parser<'_>) -> PResult<IntegerFlags> {
    let mut flags = IntegerFlags::default();
    loop {
        let Some(field) = word(p) else {
            return Ok(flags);
        };
        let flag = match field {
            "nuw" => &mut flags.nuw,
            "nsw" => &mut flags.nsw,
            "exact" => &mut flags.exact,
            "disjoint" => &mut flags.disjoint,
            _ => return Ok(flags),
        };
        if *flag {
            return Err(p.error(format!("duplicate {field} flag")));
        }
        *flag = true;
        p.next()?;
    }
}

fn fast_math_flags(p: &mut Parser<'_>) -> PResult<FastMathFlags> {
    let mut flags = FastMathFlags::default();
    loop {
        let Some(field) = word(p) else {
            return Ok(flags);
        };
        if field == "fast" {
            flags = FastMathFlags::fast();
            p.next()?;
            continue;
        }
        let flag = match field {
            "reassoc" => &mut flags.reassoc,
            "nnan" => &mut flags.nnan,
            "ninf" => &mut flags.ninf,
            "nsz" => &mut flags.nsz,
            "arcp" => &mut flags.arcp,
            "contract" => &mut flags.contract,
            "afn" => &mut flags.afn,
            _ => return Ok(flags),
        };
        *flag = true;
        p.next()?;
    }
}

fn cast_flags(p: &mut Parser<'_>) -> PResult<(CastFlags, FastMathFlags)> {
    let mut flags = CastFlags::default();
    let mut fast_math = FastMathFlags::default();
    loop {
        let Some(field) = word(p) else {
            return Ok((flags, fast_math));
        };
        if field == "fast" {
            if fast_math != FastMathFlags::default() {
                return Err(p.error("duplicate cast flag"));
            }
            fast_math = FastMathFlags::fast();
            p.next()?;
            continue;
        }
        let flag = match field {
            "nuw" => &mut flags.nuw,
            "nsw" => &mut flags.nsw,
            "nneg" => &mut flags.nneg,
            "nonnull" => &mut flags.nonnull,
            "reassoc" => &mut fast_math.reassoc,
            "nnan" => &mut fast_math.nnan,
            "ninf" => &mut fast_math.ninf,
            "nsz" => &mut fast_math.nsz,
            "arcp" => &mut fast_math.arcp,
            "contract" => &mut fast_math.contract,
            "afn" => &mut fast_math.afn,
            _ => return Ok((flags, fast_math)),
        };
        if *flag {
            return Err(p.error("duplicate cast flag"));
        }
        *flag = true;
        p.next()?;
    }
}

fn gep_flags(p: &mut Parser<'_>) -> PResult<(bool, bool, bool)> {
    let (mut inbounds, mut nusw, mut nuw) = (false, false, false);
    loop {
        let Some(field) = word(p) else {
            return Ok((inbounds, nusw, nuw));
        };
        let flag = match field {
            "inbounds" => &mut inbounds,
            "nusw" => &mut nusw,
            "nuw" => &mut nuw,
            _ => return Ok((inbounds, nusw, nuw)),
        };
        if *flag {
            return Err(p.error(format!("duplicate {field} flag")));
        }
        *flag = true;
        p.next()?;
    }
}

fn ordering(p: &mut Parser<'_>) -> PResult<AtomicOrdering> {
    let ordering = word(p)
        .and_then(|w| w.parse::<AtomicOrdering>().ok())
        .ok_or_else(|| {
            p.error(format!(
                "Expected ordering on atomic instruction, got '{}'",
                p.t
            ))
        })?;
    p.next()?;
    Ok(ordering)
}

/// `[syncscope("name")]` and `count` orderings (Python's `_maybe_parse_sync_scope` and
/// `_parse_ordering`).
fn atomic_suffix(
    p: &mut Parser<'_>,
    count: usize,
) -> PResult<(Option<Vec<u8>>, Vec<AtomicOrdering>)> {
    let mut scope = None;
    if eat_word(p, "syncscope")? {
        p.expect("(")?;
        let Token::StringLiteral(name) = &p.t else {
            return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
        };
        scope = Some(name.to_vec());
        p.next()?;
        p.expect(")")?;
    }
    let mut orderings = Vec::new();
    for _ in 0..count {
        orderings.push(ordering(p)?);
    }
    Ok((scope, orderings))
}

/// `align N`, the value checked as an alignment.
fn alignment_value(p: &mut Parser<'_>) -> PResult<u64> {
    let alignment = p.parse_unsigned("Alignment")?;
    if !crate::llvm_ir::valid_alignment(alignment) {
        return Err(p.error("invalid memory alignment"));
    }
    Ok(alignment)
}

/// After a comma: whether a metadata attachment begins here, so that the instruction is
/// complete and the comma was the attachment's (Python's `_attachment_comma_eaten`).
fn at_attachment(p: &Parser<'_>) -> bool {
    matches!(p.t, Token::MetadataName(_))
}

/// `, align N` behind a memory access, if there is one; whether the comma of an attachment was
/// eaten instead.
fn optional_alignment(p: &mut Parser<'_>) -> PResult<(Option<u64>, bool)> {
    if !p.eat_punct(",")? {
        return Ok((None, false));
    }
    if at_attachment(p) {
        return Ok((None, true));
    }
    p.expect("align")?;
    Ok((Some(alignment_value(p)?), false))
}

/// Missing alignment on a read-modify-write defaults to the store
/// size of the whole value, including all lanes of elementwise operations.
fn default_atomic_alignment(graph: &Module, ty: TypeRef) -> Option<u64> {
    let types = graph.types();
    graph
        .data_layout()
        .store_size(types, &types[ty])
        .ok()
        .filter(|size| size.is_power_of_two())
}

/// A `label %name` operand.
fn label<'a>(p: &mut Parser<'a>, graph: &mut Module, what: &str) -> PResult<TypedOperand<'a>> {
    let operand = typed_value(p, graph)?;
    if operand.0 != TypeRef::LABEL {
        return Err(p.error(format!("{what} must be a label")));
    }
    Ok(operand)
}

/// What `call`, `invoke` and `callbr` share (Python's `_parse_call_site`), behind the opcode:
/// the properties, the operands (callee, arguments, bundle inputs) and the attribute groups.
fn call_site<'a>(
    p: &mut Parser<'a>,
    graph: &mut Module,
    opcode: Opcode,
    tail_kind: TailCallKind,
    fast_math: FastMathFlags,
) -> PResult<(CallProperties, Operands<'a>, Vec<u64>)> {
    let calling_convention = calling_convention(p)?;
    let return_attributes = parameter_attributes(p, graph.types_mut())?;
    let address_space = p.maybe_parse_addrspace(p.spaces.program)?;
    let parsed_type = context_type(p, graph)?;
    let (return_type, function_type) = if let Type::Function { result, .. } = graph.ty(parsed_type)
    {
        (*result, Some(parsed_type))
    } else {
        (parsed_type, None)
    };
    let callee = p.skip_value()?;
    let callee_type = graph.intern(Type::Pointer { address_space });
    let mut operands: Operands<'_> = smallvec![(callee_type, callee)];
    // `(type [attributes] value, ...)`, possibly ending in `...`.
    p.expect("(")?;
    let mut argument_attributes = SmallVec::<[Vec<Attribute>; 8]>::new();
    let mut forward_varargs = false;
    if !p.eat_punct(")")? {
        loop {
            p.error_on_eos()?;
            if p.eat_punct("...")? {
                // Passes on the variadic arguments of a musttail caller.
                forward_varargs = true;
                p.expect(")")?;
                break;
            }
            let ty = context_type_unprepared(p, graph.types_mut())?;
            let attributes = parameter_attributes(p, graph.types_mut())?;
            let value = if ty == TypeRef::METADATA {
                metadata_operand(p, graph.types_mut())?
            } else {
                p.skip_value()?
            };
            operands.push((ty, value));
            argument_attributes.push(attributes);
            if p.eat_punct(")")? {
                break;
            }
            p.expect(",")?;
        }
    }
    let argument_types = operands.iter().skip(1).map(|&(ty, _)| ty).collect();
    let mut attribute_groups = Vec::new();
    let attributes = function_attributes(p, graph.types_mut(), &mut attribute_groups, false)?;
    // `[ "tag"(type value, ...), ... ]`
    let mut operand_bundles = Vec::new();
    if p.eat_punct("[")? {
        loop {
            p.error_on_eos()?;
            let Token::StringLiteral(tag) = &p.t else {
                return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
            };
            let tag = tag.to_vec();
            p.next()?;
            p.expect("(")?;
            let mut input_types = Vec::new();
            if !p.eat_punct(")")? {
                loop {
                    let ty = context_type(p, graph)?;
                    let value = if ty == TypeRef::METADATA {
                        metadata_operand(p, graph.types_mut())?
                    } else {
                        p.skip_value()?
                    };
                    input_types.push(ty);
                    operands.push((ty, value));
                    if p.eat_punct(")")? {
                        break;
                    }
                    p.expect(",")?;
                }
            }
            operand_bundles.push(OperandBundle { tag, input_types });
            if p.eat_punct("]")? {
                break;
            }
            p.expect(",")?;
        }
    }
    let _ = opcode;
    Ok((
        CallProperties {
            return_type,
            argument_types,

            fast_math,
            tail_kind,
            calling_convention,
            address_space,
            function_type,
            forward_varargs,
            operand_bundles,
            call_attributes: crate::llvm_ir::CallAttributes {
                return_attributes,
                argument_attributes: exact_list(argument_attributes),
                attributes,
                attribute_groups: Vec::new(),
            }
            .into(),
        },
        operands,
        attribute_groups,
    ))
}

/// A call argument's type: what `call_argument` read, without the module's binding (as the
/// old reader did, through `parse_graph_type`).
pub(super) fn context_type_unprepared(
    p: &mut Parser<'_>,
    types: &mut TypeTable,
) -> PResult<TypeRef> {
    let line = p.line;
    let ty = p.parse_source_type(types)?;
    types[ty]
        .validate(types)
        .map_err(|err| error(line, err.to_string()))?;
    Ok(Type::into_opaque_pointers(types, ty))
}

/// `fastcc` and its like, `cc N`, `ccN` or `riscv_vls_cc(N)`; C if there is none (Python's
/// `_maybe_parse_calling_conv`).
pub(super) fn calling_convention(p: &mut Parser<'_>) -> PResult<CallingConvention> {
    let Some(word) = word(p) else {
        return Ok(CallingConvention::C);
    };
    if word == "cc" {
        p.next()?;
        let number = p.parse_unsigned("Calling convention")?;
        return u16::try_from(number)
            .ok()
            .and_then(CallingConvention::from_number)
            .ok_or_else(|| p.error("invalid calling convention number"));
    }
    if word == "riscv_vls_cc" {
        p.next()?;
        p.expect("(")?;
        let length = p.parse_unsigned("Vector length")?;
        p.expect(")")?;
        return u32::try_from(length)
            .ok()
            .and_then(CallingConvention::from_riscv_vector_length)
            .ok_or_else(|| p.error("Invalid RISC-V VLS ABI vector length"));
    }
    if let Some(number) = word.strip_prefix("cc")
        && !number.is_empty()
        && number.bytes().all(|b| b.is_ascii_digit())
    {
        // Old IR writes the number right behind: `cc10`.
        p.next()?;
        return number
            .parse::<u16>()
            .ok()
            .and_then(CallingConvention::from_number)
            .ok_or_else(|| p.error("invalid calling convention number"));
    }
    if let Some(convention) = crate::llvm_parse::parse_calling_convention(word) {
        p.next()?;
        return Ok(convention);
    }
    Ok(CallingConvention::C)
}

/// Whether the token under the cursor names an attribute (Python's `ATTRIBUTES` and
/// `_is_attribute_word`).
fn at_attribute_word(p: &Parser<'_>) -> bool {
    match p.t {
        Token::Keyword(w) => matches!(
            w,
            "allocalign"
                | "allocptr"
                | "alwaysinline"
                | "builtin"
                | "cold"
                | "convergent"
                | "coro_only_destroy_when_complete"
                | "dead_on_unwind"
                | "disable_sanitizer_instrumentation"
                | "fn_ret_thunk_extern"
                | "hot"
                | "immarg"
                | "inreg"
                | "inlinehint"
                | "jumptable"
                | "minsize"
                | "mustprogress"
                | "naked"
                | "nest"
                | "noalias"
                | "nobuiltin"
                | "nocallback"
                | "nocapture"
                | "nocf_check"
                | "noduplicate"
                | "nofree"
                | "noimplicitfloat"
                | "noinline"
                | "nomerge"
                | "noprofile"
                | "norecurse"
                | "noredzone"
                | "noreturn"
                | "nosanitize_bounds"
                | "nosanitize_coverage"
                | "nosync"
                | "noundef"
                | "nounwind"
                | "nonlazybind"
                | "nonnull"
                | "null_pointer_is_valid"
                | "optforfuzzing"
                | "optdebug"
                | "optsize"
                | "optnone"
                | "presplitcoroutine"
                | "readnone"
                | "readonly"
                | "returned"
                | "returns_twice"
                | "signext"
                | "safestack"
                | "sanitize_address"
                | "sanitize_hwaddress"
                | "sanitize_memtag"
                | "sanitize_memory"
                | "sanitize_thread"
                | "shadowcallstack"
                | "skipprofile"
                | "speculatable"
                | "speculative_load_hardening"
                | "ssp"
                | "sspreq"
                | "sspstrong"
                | "strictfp"
                | "swiftasync"
                | "swifterror"
                | "swiftself"
                | "willreturn"
                | "writable"
                | "writeonly"
                | "zeroext"
                | "byref"
                | "byval"
                | "elementtype"
                | "inalloca"
                | "preallocated"
                | "sret"
                | "align"
                | "allockind"
                | "allocsize"
                | "dereferenceable"
                | "dereferenceable_or_null"
                | "memory"
                | "nofpclass"
                | "alignstack"
                | "uwtable"
                | "vscale_range"
                | "range"
                | "captures"
        ),
        Token::Identifier(w) => ATTRIBUTE_WORDS.contains(&w),
        _ => false,
    }
}

/// One attribute from its spelling, as the old reader made it (`take_attribute`).
fn attribute_from(
    p: &Parser<'_>,
    types: &mut TypeTable,
    spelling: &[u8],
    line: usize,
) -> PResult<Attribute> {
    if let Some((keyword, number)) = spelling.split_once_at(b' ')
        && matches!(keyword, b"align" | b"alignstack")
        && let Some(value) = parse_attribute_integer(number.trim_ascii())
    {
        return Ok(Attribute::Integer {
            kind: keyword
                .parse_ascii()
                .map_err(|_| error(line, "unknown attribute kind"))?,
            value,
        });
    }
    parse_attribute(types, spelling, line, p.spaces)
}

/// `list` as a `Vec` without room to spare (`into_vec` leaves room for four elements).
fn exact_list<const N: usize, T>(list: SmallVec<[T; N]>) -> Vec<T> {
    let mut exact = Vec::with_capacity(list.len());
    exact.extend(list);
    exact
}

/// Read one attribute common to parameter and function lists.
fn read_attribute(p: &mut Parser<'_>, types: &mut TypeTable) -> PResult<Option<Attribute>> {
    let start = p.start;
    let line = p.line;
    if let Token::StringLiteral(_) = p.t {
        p.next()?;
        if p.eat_punct("=")? {
            let Token::StringLiteral(_) = p.t else {
                return Err(p.error(format!("Expected StringLiteral, got '{}'", p.t)));
            };
            p.next()?;
        }
    } else if at_attribute_word(p) {
        let name = word(p).unwrap_or_default();
        p.next()?;
        if matches!(name, "align" | "alignstack") && matches!(p.t, Token::Integer(_)) {
            p.next()?;
        } else if p.is_punct("(") {
            p.skip_group()?;
        } else if name != "uwtable"
            && let Ok(kind) = name.parse::<AttributeKind>()
            && Attribute::Flag(kind).is_well_formed()
        {
            // A bare flag already has its complete spelling. Keep the
            // lookahead above for arguments and the general reader for
            // implicit defaults, legacy spellings and malformed flags.
            return Ok(Some(Attribute::Flag(kind)));
        }
    } else {
        return Ok(None);
    }
    let spelling = p.spelling(start);
    attribute_from(p, types, &spelling, line).map(Some)
}

/// The attributes of a parameter, an argument or a return value (Python's
/// `_maybe_parse_argument_attrs`).
pub(super) fn parameter_attributes(
    p: &mut Parser<'_>,
    types: &mut TypeTable,
) -> PResult<Vec<Attribute>> {
    // Collected aside, so that the list kept has no room to spare.
    let mut attributes = SmallVec::<[Attribute; 4]>::new();
    loop {
        let Some(attribute) = read_attribute(p, types)? else {
            return Ok(exact_list(attributes));
        };
        attributes.push(attribute);
    }
}

/// The attributes of a function, a global or a call site, with `#N` group references
/// (Python's `_parse_attributes`). In a function header `align N` is a property of the
/// function, written behind its attributes (`in_function_header`).
pub(super) fn function_attributes(
    p: &mut Parser<'_>,
    types: &mut TypeTable,
    groups: &mut Vec<u64>,
    in_function_header: bool,
) -> PResult<Vec<Attribute>> {
    let mut attributes = SmallVec::<[Attribute; 4]>::new();
    loop {
        if in_function_header && is_word(p, "align") {
            return Ok(exact_list(attributes));
        }
        if let Token::AttrGroupId(digits) = p.t {
            groups.push(
                digits
                    .parse()
                    .map_err(|_| p.error("invalid attribute group reference"))?,
            );
            p.next()?;
            continue;
        }
        let Some(attribute) = read_attribute(p, types)? else {
            return Ok(exact_list(attributes));
        };
        attributes.push(attribute);
    }
}

/// One instruction (Python's `_parse_instruction`): an optional `%name =`, the operation and
/// its metadata attachments.
pub(super) fn parse_instruction_tokens<'a>(
    p: &mut Parser<'a>,
    graph: &mut Module,
) -> PResult<ParsedInstruction<'a>> {
    let line = p.line;
    let name = if matches!(p.t, Token::ValueName(_) | Token::ValueId(_)) {
        let name = defined_name(p)?;
        p.expect("=")?;
        name
    } else {
        None
    };
    let tail_kind = match word(p) {
        Some("tail") => TailCallKind::Tail,
        Some("musttail") => TailCallKind::MustTail,
        Some("notail") => TailCallKind::NoTail,
        _ => TailCallKind::None,
    };
    if tail_kind != TailCallKind::None {
        p.next()?;
    }
    let spelling =
        word(p).ok_or_else(|| p.error(format!("Expected instruction, got '{}'", p.t)))?;
    let opcode = Opcode::from_keyword(spelling)
        .ok_or_else(|| p.error(format!("Expected instruction, got '{}'", p.t)))?;
    if tail_kind != TailCallKind::None && opcode != Opcode::Call {
        return Err(p.error("tail marker requires call"));
    }
    p.next()?;
    let mut parsed = ParsedInstruction {
        name,
        opcode,
        result_type: None,
        operands: Operands::new(),
        flags: IntegerFlags::default(),
        fast_math_flags: FastMathFlags::default(),
        cast_flags: CastFlags::default(),
        icmp_properties: None,
        fcmp_properties: None,
        gep_properties: None,
        aggregate_indices: None,
        memory_properties: None,
        fence_properties: None,
        cmpxchg_properties: None,
        atomic_rmw_properties: None,
        sync_scope: None,
        landing_pad_properties: None,
        catch_switch_properties: None,
        alloca_properties: None,
        call_properties: None,
        call_attribute_groups: Vec::new(),
        metadata: SmallVec::new(),
    };
    let comma_eaten = operation(p, graph, &mut parsed, tail_kind)?;
    // `, !kind !node` attachments.
    let mut first = true;
    loop {
        // The comma of the first attachment may have been eaten by the operation.
        let attached = if first && comma_eaten {
            true
        } else {
            p.eat_punct(",")?
        };
        if !attached {
            break;
        }
        first = false;
        let Token::MetadataName(kind) = &p.t else {
            return Err(p.error(format!("Expected MetadataName, got '{}'", p.t)));
        };
        let kind = graph.metadata_kinds.register(kind);
        p.next()?;
        let start = p.start;
        p.skip_metadata()?;
        parsed.metadata.push((kind, p.spelling(start)));
    }
    if parsed.name.is_some() && parsed.result_type.is_none() {
        return Err(error(line, "instruction result does not match its opcode"));
    }
    Ok(parsed)
}

/// The operation behind the opcode, into `parsed`; whether the comma of a metadata
/// attachment was eaten (Python's `_parse_operation`).
fn operation<'a>(
    p: &mut Parser<'a>,
    graph: &mut Module,
    parsed: &mut ParsedInstruction<'a>,
    tail_kind: TailCallKind,
) -> PResult<bool> {
    let opcode = parsed.opcode;
    let mut comma_eaten = false;
    let (result_type, operands): (_, Operands<'a>) = match opcode {
        Opcode::Unreachable => (None, Operands::new()),
        Opcode::Ret => {
            // `void` may also be the start of a function type: `ret void ()* null`.
            let ty = context_type(p, graph)?;
            if ty == TypeRef::VOID {
                (None, Operands::new())
            } else {
                (None, smallvec![(ty, p.skip_value()?)])
            }
        }
        Opcode::Br => {
            let first = typed_value(p, graph)?;
            if first.0 == TypeRef::LABEL {
                (None, smallvec![first])
            } else {
                p.expect(",")?;
                let yes = typed_value(p, graph)?;
                p.expect(",")?;
                let no = typed_value(p, graph)?;
                if first.0 != TypeRef::I1 || yes.0 != TypeRef::LABEL || no.0 != TypeRef::LABEL {
                    return Err(p.error("branch operand types are invalid"));
                }
                (None, smallvec![first, yes, no])
            }
        }
        Opcode::Switch => {
            let condition = typed_value(p, graph)?;
            p.expect(",")?;
            let default = typed_value(p, graph)?;
            if !matches!(graph.ty(condition.0), Type::Integer(_)) || default.0 != TypeRef::LABEL {
                return Err(p.error("invalid switch condition or default destination"));
            }
            p.expect("[")?;
            let mut operands: Operands<'_> = smallvec![condition.clone(), default];
            while !p.eat_punct("]")? {
                p.error_on_eos()?;
                let case_type = context_type_unprepared(p, graph.types_mut())?;
                if !matches!(graph.ty(case_type), Type::Integer(_)) {
                    return Err(p.error("switch case requires an integer type"));
                }
                if case_type != condition.0 {
                    return Err(p.error("switch case type mismatch"));
                }
                let value = p.skip_value()?;
                operands.push((case_type, value));
                p.expect(",")?;
                operands.push(label(p, graph, "switch case destination")?);
            }
            (None, operands)
        }
        Opcode::IndirectBr => {
            let address = typed_value(p, graph)?;
            if !matches!(
                graph.ty(address.0),
                Type::Pointer { .. } | Type::TypedPointer { .. }
            ) {
                return Err(p.error("indirectbr address must be a pointer"));
            }
            p.expect(",")?;
            p.expect("[")?;
            let mut operands: Operands<'_> = smallvec![address];
            if !p.eat_punct("]")? {
                loop {
                    operands.push(label(p, graph, "indirectbr destination")?);
                    if p.eat_punct("]")? {
                        break;
                    }
                    p.expect(",")?;
                }
            }
            (None, operands)
        }
        Opcode::Phi => {
            parsed.fast_math_flags = fast_math_flags(p)?;
            let ty = context_type(p, graph)?;
            let mut operands: Operands<'_> = Operands::new();
            // A phi of an unreachable block may have no incoming value.
            while p.is_punct("[") {
                p.expect("[")?;
                let value = p.skip_value()?;
                p.expect(",")?;
                let block = p.skip_value()?;
                p.expect("]")?;
                operands.push((ty, value));
                operands.push((TypeRef::LABEL, block));
                if !p.eat_punct(",")? {
                    break;
                }
                if at_attachment(p) {
                    comma_eaten = true;
                    break;
                }
            }
            (Some(ty), operands)
        }
        Opcode::ICmp => {
            let samesign = eat_word(p, "samesign")?;
            let predicate = word(p)
                .and_then(|w| w.parse::<IcmpPredicate>().ok())
                .ok_or_else(|| p.error(format!("Expected icmp predicate, got '{}'", p.t)))?;
            p.next()?;
            parsed.icmp_properties = Some(IcmpProperties {
                predicate,
                samesign,
            });
            let ty = context_type(p, graph)?;
            let result = match graph.ty(ty) {
                Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. } => TypeRef::I1,
                &Type::Vector {
                    count,
                    scalable,
                    element,
                } if matches!(
                    graph.ty(element),
                    Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. }
                ) =>
                {
                    graph.intern(Type::Vector {
                        count,
                        scalable,
                        element: TypeRef::I1,
                    })
                }
                _ => return Err(p.error("icmp requires integer or pointer operands")),
            };
            let left = p.skip_value()?;
            p.expect(",")?;
            let right = p.skip_value()?;
            (Some(result), smallvec![(ty, left), (ty, right)])
        }
        Opcode::FCmp => {
            let flags = fast_math_flags(p)?;
            let predicate = word(p)
                .and_then(|w| w.parse::<FcmpPredicate>().ok())
                .ok_or_else(|| p.error(format!("Expected fcmp predicate, got '{}'", p.t)))?;
            p.next()?;
            parsed.fcmp_properties = Some(FcmpProperties { predicate, flags });
            let ty = context_type(p, graph)?;
            let result = floating_comparison_type(graph.types(), graph.ty(ty))
                .ok_or_else(|| p.error("fcmp requires floating operands"))?;
            let result = graph.intern(result);
            let left = p.skip_value()?;
            p.expect(",")?;
            let right = p.skip_value()?;
            (Some(result), smallvec![(ty, left), (ty, right)])
        }
        Opcode::FNeg => {
            parsed.fast_math_flags = fast_math_flags(p)?;
            let operand = typed_value(p, graph)?;
            if !floating_type(graph.types(), graph.ty(operand.0)) {
                return Err(p.error("fneg requires floating operand"));
            }
            (Some(operand.0), smallvec![operand])
        }
        Opcode::FAdd | Opcode::FSub | Opcode::FMul | Opcode::FDiv | Opcode::FRem => {
            parsed.fast_math_flags = fast_math_flags(p)?;
            let ty = context_type(p, graph)?;
            if !floating_type(graph.types(), graph.ty(ty)) {
                return Err(p.error("floating arithmetic requires floating operands"));
            }
            let left = p.skip_value()?;
            p.expect(",")?;
            let right = p.skip_value()?;
            (Some(ty), smallvec![(ty, left), (ty, right)])
        }
        Opcode::Select => {
            parsed.fast_math_flags = fast_math_flags(p)?;
            let condition = typed_value(p, graph)?;
            p.expect(",")?;
            let yes = typed_value(p, graph)?;
            p.expect(",")?;
            let no = typed_value(p, graph)?;
            let vector_condition = matches!((graph.ty(condition.0), graph.ty(yes.0)),
                (Type::Vector { count: a, scalable: sa, element }, Type::Vector { count: b, scalable: sb, .. })
                    if a == b && sa == sb && *element == TypeRef::I1);
            if !(condition.0 == TypeRef::I1 || vector_condition) || yes.0 != no.0 {
                return Err(p.error("select operand types are invalid"));
            }
            (Some(yes.0), smallvec![condition, yes, no])
        }
        Opcode::Freeze => {
            let value = typed_value(p, graph)?;
            (Some(value.0), smallvec![value])
        }
        Opcode::ExtractValue | Opcode::InsertValue => {
            let aggregate = typed_value(p, graph)?;
            let mut operands: Operands<'_> = smallvec![aggregate.clone()];
            if opcode == Opcode::InsertValue {
                p.expect(",")?;
                operands.push(typed_value(p, graph)?);
            }
            let mut indices = Vec::new();
            while p.eat_punct(",")? {
                if at_attachment(p) {
                    comma_eaten = true;
                    break;
                }
                indices.push(p.parse_unsigned("Index")?);
            }
            let member_type = graph
                .aggregate_member_type(graph.ty(aggregate.0), &indices)
                .map_err(|err| p.error(format!("{err:?}")))?;
            let result = if opcode == Opcode::InsertValue {
                if operands[1].0 != member_type {
                    return Err(p.error("inserted value type mismatch"));
                }
                aggregate.0
            } else {
                member_type
            };
            parsed.aggregate_indices = Some(indices);
            (Some(result), operands)
        }
        Opcode::ExtractElement | Opcode::InsertElement | Opcode::ShuffleVector => {
            let count = if opcode == Opcode::ExtractElement {
                2
            } else {
                3
            };
            let mut operands: Operands<'_> = Operands::new();
            for index in 0..count {
                if index > 0 {
                    p.expect(",")?;
                }
                operands.push(typed_value(p, graph)?);
            }
            let &Type::Vector {
                count: _,
                scalable,
                element,
            } = graph.ty(operands[0].0)
            else {
                return Err(p.error("expected vector operand"));
            };
            let integer = |ty: TypeRef| matches!(graph.ty(ty), Type::Integer(_));
            let result = match opcode {
                Opcode::ExtractElement => {
                    if !integer(operands[1].0) {
                        return Err(p.error("vector index must be an integer"));
                    }
                    element
                }
                Opcode::InsertElement => {
                    if operands[1].0 != element || !integer(operands[2].0) {
                        return Err(p.error("invalid inserted element or index type"));
                    }
                    operands[0].0
                }
                _ => {
                    if operands[1].0 != operands[0].0 {
                        return Err(p.error("shuffle vectors must have the same type"));
                    }
                    let &Type::Vector {
                        count: mask_count,
                        scalable: mask_scalable,
                        element: mask_element,
                    } = graph.ty(operands[2].0)
                    else {
                        return Err(p.error("shuffle mask must be a vector"));
                    };
                    if mask_scalable != scalable || mask_element != TypeRef::I32 {
                        return Err(p.error("invalid shuffle mask type"));
                    }
                    graph.intern(Type::Vector {
                        count: mask_count,
                        scalable,
                        element,
                    })
                }
            };
            (Some(result), operands)
        }
        Opcode::Trunc
        | Opcode::ZExt
        | Opcode::SExt
        | Opcode::FPTrunc
        | Opcode::FPExt
        | Opcode::FPToUI
        | Opcode::FPToSI
        | Opcode::UIToFP
        | Opcode::SIToFP
        | Opcode::IntToPtr
        | Opcode::PtrToInt
        | Opcode::PtrToAddr
        | Opcode::BitCast
        | Opcode::AddrSpaceCast => {
            let (flags, fast) = cast_flags(p)?;
            parsed.cast_flags = flags;
            parsed.fast_math_flags = fast;
            let source = typed_value(p, graph)?;
            p.expect("to")?;
            let ty = context_type(p, graph)?;
            (Some(ty), smallvec![source])
        }
        Opcode::GetElementPtr => {
            let (inbounds, nusw, nuw) = gep_flags(p)?;
            let source_element_type = context_type(p, graph)?;
            p.expect(",")?;
            let base = typed_value(p, graph)?;
            let mut shape = gep_shape(graph.types(), graph.ty(base.0), true)
                .ok_or_else(|| p.error("GEP base must be a pointer or vector of pointers"))?;
            let address_space = match graph.ty(base.0) {
                Type::Pointer { address_space } => *address_space,
                Type::Vector { element, .. } => match graph.ty(*element) {
                    Type::Pointer { address_space } => *address_space,
                    _ => unreachable!(),
                },
                _ => unreachable!(),
            };
            let mut operands: Operands<'_> = smallvec![base];
            while p.eat_punct(",")? {
                if at_attachment(p) {
                    comma_eaten = true;
                    break;
                }
                let operand = typed_value(p, graph)?;
                let index_shape = gep_shape(graph.types(), graph.ty(operand.0), false)
                    .ok_or_else(|| p.error("GEP index must be an integer or vector of integers"))?;
                if let Some(index_shape) = index_shape {
                    if shape.is_some_and(|shape| shape != index_shape) {
                        return Err(p.error("GEP vector lane mismatch"));
                    }
                    shape = Some(index_shape);
                }
                operands.push(operand);
            }
            let pointer = graph.intern(Type::Pointer { address_space });
            let result_type = match shape {
                Some((count, scalable)) => graph.intern(Type::Vector {
                    count,
                    scalable,
                    element: pointer,
                }),
                None => pointer,
            };
            parsed.gep_properties = Some(GepProperties {
                source_element_type,
                inbounds,
                nusw,
                nuw,
                inrange: None,
                ptr_add: false,
            });
            (Some(result_type), operands)
        }
        Opcode::Load | Opcode::Store => {
            let mut volatile = false;
            let mut atomic = false;
            let mut elementwise = false;
            loop {
                let flag = match word(p) {
                    Some("atomic") => &mut atomic,
                    Some("volatile") => &mut volatile,
                    Some("elementwise") => &mut elementwise,
                    _ => break,
                };
                if *flag {
                    return Err(p.error(format!("duplicate {} marker", p.t)));
                }
                *flag = true;
                p.next()?;
            }
            if elementwise && !atomic {
                return Err(p.error("elementwise access requires atomic"));
            }
            let first = if opcode == Opcode::Load {
                let ty = context_type(p, graph)?;
                (ty, Spelling::default())
            } else {
                typed_value(p, graph)?
            };
            p.expect(",")?;
            let pointer = typed_value(p, graph)?;
            if !matches!(
                graph.ty(pointer.0),
                Type::Pointer { .. } | Type::TypedPointer { .. }
            ) {
                return Err(p.error("memory access requires pointer"));
            }
            let (scope, orderings) = if atomic {
                atomic_suffix(p, 1)?
            } else {
                (None, Vec::new())
            };
            parsed.sync_scope = scope;
            let (alignment, eaten) = optional_alignment(p)?;
            comma_eaten = eaten;
            parsed.memory_properties = Some(MemoryProperties {
                volatile,
                alignment,
                atomic: atomic.then(|| AtomicAccess {
                    ordering: orderings[0],
                    sync_scope: None,
                    elementwise,
                }),
            });
            if opcode == Opcode::Load {
                (Some(first.0), smallvec![pointer])
            } else {
                (None, smallvec![first, pointer])
            }
        }
        Opcode::CatchSwitch | Opcode::CatchPad | Opcode::CleanupPad => {
            p.expect("within")?;
            let parent = p.skip_value()?;
            let mut operands: Operands<'_> = smallvec![(TypeRef::TOKEN, parent)];
            p.expect("[")?;
            if !p.eat_punct("]")? {
                loop {
                    let operand = typed_value(p, graph)?;
                    if opcode == Opcode::CatchSwitch && operand.0 != TypeRef::LABEL {
                        return Err(p.error("catchswitch handler must be a label"));
                    }
                    operands.push(operand);
                    if p.eat_punct("]")? {
                        break;
                    }
                    p.expect(",")?;
                }
            }
            if opcode == Opcode::CatchSwitch {
                p.expect("unwind")?;
                let unwind_to_caller = if eat_word(p, "to")? {
                    p.expect("caller")?;
                    true
                } else {
                    operands.push(label(p, graph, "catchswitch unwind destination")?);
                    false
                };
                parsed.catch_switch_properties = Some(CatchSwitchProperties { unwind_to_caller });
            }
            (Some(TypeRef::TOKEN), operands)
        }
        Opcode::CatchRet => {
            p.expect("from")?;
            let pad = p.skip_value()?;
            p.expect("to")?;
            let destination = label(p, graph, "catchret destination")?;
            (None, smallvec![(TypeRef::TOKEN, pad), destination])
        }
        Opcode::CleanupRet => {
            p.expect("from")?;
            let pad = p.skip_value()?;
            p.expect("unwind")?;
            let mut operands: Operands<'_> = smallvec![(TypeRef::TOKEN, pad)];
            if eat_word(p, "to")? {
                p.expect("caller")?;
            } else {
                operands.push(label(p, graph, "cleanupret unwind destination")?);
            }
            (None, operands)
        }
        Opcode::Resume => (None, smallvec![typed_value(p, graph)?]),
        Opcode::LandingPad => {
            let ty = context_type(p, graph)?;
            let mut cleanup = false;
            let mut clauses = Vec::new();
            let mut operands: Operands<'_> = Operands::new();
            loop {
                let kind = match word(p) {
                    Some("cleanup") => {
                        if cleanup {
                            return Err(p.error("duplicate landingpad cleanup"));
                        }
                        cleanup = true;
                        p.next()?;
                        continue;
                    }
                    Some("catch") => LandingPadClause::Catch,
                    Some("filter") => LandingPadClause::Filter,
                    _ => break,
                };
                p.next()?;
                operands.push(typed_value(p, graph)?);
                clauses.push(kind);
            }
            parsed.landing_pad_properties = Some(LandingPadProperties { cleanup, clauses });
            (Some(ty), operands)
        }
        Opcode::VAArg => {
            let pointer = typed_value(p, graph)?;
            p.expect(",")?;
            let ty = context_type(p, graph)?;
            (Some(ty), smallvec![pointer])
        }
        Opcode::Fence => {
            let (scope, orderings) = atomic_suffix(p, 1)?;
            parsed.sync_scope = scope;
            parsed.fence_properties = Some(FenceProperties {
                ordering: orderings[0],
                sync_scope: None,
            });
            (None, Operands::new())
        }
        Opcode::CmpXchg => {
            let mut weak = false;
            let mut volatile = false;
            loop {
                let flag = match word(p) {
                    Some("weak") => &mut weak,
                    Some("volatile") => &mut volatile,
                    _ => break,
                };
                if *flag {
                    return Err(p.error(format!("duplicate {} marker", p.t)));
                }
                *flag = true;
                p.next()?;
            }
            let pointer = typed_value(p, graph)?;
            p.expect(",")?;
            let old = typed_value(p, graph)?;
            p.expect(",")?;
            let new = typed_value(p, graph)?;
            if old.0 != new.0 {
                return Err(p.error("cmpxchg value types differ"));
            }
            let (scope, orderings) = atomic_suffix(p, 2)?;
            let (alignment, eaten) = optional_alignment(p)?;
            comma_eaten = eaten;
            let result = graph.intern(Type::Struct {
                fields: vec![old.0, TypeRef::I1],
                packed: false,
            });
            parsed.sync_scope = scope;
            parsed.cmpxchg_properties = Some(CmpXchgProperties {
                weak,
                volatile,
                success: orderings[0],
                failure: orderings[1],
                sync_scope: None,
                alignment: alignment.or_else(|| default_atomic_alignment(graph, new.0)),
            });
            (Some(result), smallvec![pointer, old, new])
        }
        Opcode::AtomicRmw => {
            let mut volatile = false;
            let mut elementwise = false;
            loop {
                let flag = match word(p) {
                    Some("volatile") => &mut volatile,
                    Some("elementwise") => &mut elementwise,
                    _ => break,
                };
                if *flag {
                    return Err(p.error(format!("duplicate {} marker", p.t)));
                }
                *flag = true;
                p.next()?;
            }
            let operation = word(p)
                .and_then(|w| w.parse::<AtomicRmwOperation>().ok())
                .ok_or_else(|| {
                    p.error(format!(
                        "Expected binary operation in atomicrmw, got '{}'",
                        p.t
                    ))
                })?;
            p.next()?;
            let pointer = typed_value(p, graph)?;
            p.expect(",")?;
            let value = typed_value(p, graph)?;
            let (scope, orderings) = atomic_suffix(p, 1)?;
            let (alignment, eaten) = optional_alignment(p)?;
            comma_eaten = eaten;
            parsed.sync_scope = scope;
            parsed.atomic_rmw_properties = Some(AtomicRmwProperties {
                operation,
                volatile,
                atomic: AtomicAccess {
                    ordering: orderings[0],
                    sync_scope: None,
                    elementwise,
                },
                alignment: alignment.or_else(|| default_atomic_alignment(graph, value.0)),
            });
            (Some(value.0), smallvec![pointer, value])
        }
        Opcode::Alloca => {
            let mut inalloca = false;
            let mut swifterror = false;
            loop {
                let flag = match word(p) {
                    Some("inalloca") => &mut inalloca,
                    Some("swifterror") => &mut swifterror,
                    _ => break,
                };
                if *flag {
                    return Err(p.error(format!("duplicate {} flag", p.t)));
                }
                *flag = true;
                p.next()?;
            }
            let allocated_type = context_type(p, graph)?;
            let mut count = None;
            let mut alignment = None;
            let mut address_space = None;
            while p.eat_punct(",")? {
                if at_attachment(p) {
                    comma_eaten = true;
                    break;
                }
                if eat_word(p, "align")? {
                    if alignment.is_some() {
                        return Err(p.error("duplicate alloca alignment"));
                    }
                    alignment = Some(alignment_value(p)?);
                } else if is_word(p, "addrspace") {
                    if address_space.is_some() {
                        return Err(p.error("duplicate alloca address space"));
                    }
                    address_space = Some(p.maybe_parse_addrspace(0)?);
                } else if count.is_none() {
                    let operand = typed_value(p, graph)?;
                    if !matches!(graph.ty(operand.0), Type::Integer(_)) {
                        return Err(p.error("alloca count must be integer"));
                    }
                    count = Some(operand);
                } else {
                    return Err(p.error("unexpected alloca field"));
                }
            }
            let address_space = address_space.unwrap_or(0);
            parsed.alloca_properties = Some(AllocaProperties {
                allocated_type,
                inalloca,
                swifterror,
                alignment,
                address_space,
            });
            (
                Some(graph.intern(Type::Pointer { address_space })),
                count.into_iter().collect(),
            )
        }
        Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
            let fast = fast_math_flags(p)?;
            parsed.fast_math_flags = fast;
            let (properties, mut operands, groups) = call_site(p, graph, opcode, tail_kind, fast)?;
            if opcode == Opcode::Invoke {
                p.expect("to")?;
                operands.push(label(p, graph, "invoke normal destination")?);
                p.expect("unwind")?;
                operands.push(label(p, graph, "invoke unwind destination")?);
            } else if opcode == Opcode::CallBr {
                p.expect("to")?;
                operands.push(label(p, graph, "callbr fallthrough destination")?);
                p.expect("[")?;
                if !p.eat_punct("]")? {
                    loop {
                        operands.push(label(p, graph, "callbr destination")?);
                        if p.eat_punct("]")? {
                            break;
                        }
                        p.expect(",")?;
                    }
                }
            }
            let return_type = properties.return_type;
            parsed.call_properties = Some(properties);
            parsed.call_attribute_groups = groups;
            (
                if return_type == TypeRef::VOID {
                    None
                } else {
                    Some(return_type)
                },
                operands,
            )
        }
        Opcode::Add
        | Opcode::Sub
        | Opcode::Mul
        | Opcode::UDiv
        | Opcode::SDiv
        | Opcode::URem
        | Opcode::SRem
        | Opcode::Shl
        | Opcode::LShr
        | Opcode::AShr
        | Opcode::And
        | Opcode::Or
        | Opcode::Xor => {
            parsed.flags = integer_flags(p)?;
            let ty = context_type(p, graph)?;
            if !(matches!(graph.ty(ty), Type::Integer(_))
                || matches!(graph.ty(ty), Type::Vector { element, .. } if matches!(graph.ty(*element), Type::Integer(_))))
            {
                return Err(p.error("integer arithmetic requires an integer type"));
            }
            let left = p.skip_value()?;
            p.expect(",")?;
            let right = p.skip_value()?;
            (Some(ty), smallvec![(ty, left), (ty, right)])
        }
        _ => return Err(p.error(format!("unsupported value opcode: {:?}", parsed.opcode))),
    };
    parsed.result_type = result_type;
    parsed.operands = operands;
    Ok(comma_eaten)
}
