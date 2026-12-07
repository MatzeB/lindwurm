//! The x87 instructions made on demand (Python `x86/fp80_call.py` `opcode(home=True)` and
//! `x86/fp80_expression.py` `direct_input_opcode`): defined once per process with
//! [`Opcode::define`], the same opcode for the same name.
//!
//! - A scalar x87 call result drained to a private home: the `__HOME` form of the call that
//!   drains one 80-bit result, which stores it with `fstpt $a` and defines no register.
//! - A reader of x87 values with some inputs loaded directly (`__DIRECT`): the register operand
//!   of each such input becomes a state dependency, and the program loads the input from memory
//!   (`flds`, `fldl`, `fldt` of `$fp80_in<N>`) or as a constant (`fldz`, `fld1`).
use super::gen_tables::folds::x87_call_form;
use super::instructions::*;

const DIRECT_SUFFIX: &str = "__DIRECT";
const HOME_SUFFIX: &str = "__HOME";
/// The address names of the direct inputs, by operand index.
const DIRECT_ADDRESSES: [&str; 9] = [
    "fp80_in0", "fp80_in1", "fp80_in2", "fp80_in3", "fp80_in4", "fp80_in5", "fp80_in6", "fp80_in7",
    "fp80_in8",
];

/// The native calls that have a home form: the ordinary calls, not the invokes.
const HOME_NATIVES: [Opcode; 3] = [CALL64pcrel32, CALL64r, CALL64m];

/// The bits a memory load of a direct input reads (Python's `_DIRECT_LOAD_BITS`); `None` for the
/// constants `z` and `1`.
fn load_bits(suffix: char) -> Option<i16> {
    match suffix {
        's' => Some(32),
        'l' => Some(64),
        't' => Some(80),
        _ => None,
    }
}

/// The form of `call` that drains its one 80-bit result to a private home (Python's
/// `fp80_call.home_opcode`): none for any other call.
pub fn home_opcode(call: Opcode) -> Option<Opcode> {
    HOME_NATIVES
        .into_iter()
        .find(|&native| x87_call_form(native, &[(0, 80)]) == Some(call))
        .map(|native| home_call(native, call))
}

/// `fp80_call.opcode(native, ((0, 80),), home=True)`: the native call's operands and an 80-bit
/// home `a`, with the scratch fields of the drained form.
fn home_call(native: Opcode, drained: Opcode) -> Opcode {
    let info = drained.info();
    let operands: Vec<OperandSpec> = info
        .operands()
        .iter()
        .filter_map(|spec| match *spec {
            OperandSpec::Address {
                name: "a", kind, ..
            } => Some(OperandSpec::Address {
                name: "a",
                bits: 80,
                kind,
            }),
            OperandSpec::Address {
                name: "b" | "cw" | "trunc_cw",
                ..
            } => None,
            other => Some(other),
        })
        .collect();
    Opcode::define(
        format!("{}{HOME_SUFFIX}", drained.name()),
        Some(format!("{}\n\tfstpt\t$a", native.info().asm)),
        info.traits,
        info.control_flow,
        operands,
        info.properties().to_vec(),
    )
}

/// Whether the instruction calls and drains x87 results (Python's `fp80_call.is_call`): the
/// generated `X87_CALL__` forms and their homes.
pub fn is_call(opcode: Opcode) -> bool {
    opcode.name().starts_with("X87_CALL__")
}

/// Whether the instruction's properties hold an x87 expression program (Python's
/// `isinstance(properties, ExpressionProperties)`).
pub fn is_expression(opcode: Opcode) -> bool {
    opcode
        .info()
        .properties()
        .iter()
        .any(|field| field.name == "program" && field.kind == PropKind::Template)
}

/// `original` with the inputs `loads` names read directly (Python's `direct_input_opcode`): by
/// operand index, `s`, `l` or `t` for a load of that width from `$fp80_in<index>`, `z` or `1` for
/// `fldz` or `fld1`. Input indices stay as they were; each such register operand becomes a state
/// dependency.
pub fn direct_input_opcode(original: Opcode, loads: &[(usize, char)]) -> Opcode {
    let name = format!(
        "{}{DIRECT_SUFFIX}{}",
        original.name(),
        loads
            .iter()
            .map(|(index, suffix)| format!("{index}{suffix}"))
            .collect::<Vec<_>>()
            .join("_")
    );
    let info = original.info();
    let mut operands = info.operands().to_vec();
    let scratch = |name: &'static str| PropField::new(PropKind::Address(AddressKind::Plain), name);
    let mut properties = vec![
        scratch("a"),
        scratch("b"),
        scratch("cw"),
        scratch("trunc_cw"),
        PropField::new(PropKind::Template, "program"),
    ];
    if operands
        .iter()
        .any(|spec| matches!(spec, OperandSpec::Address { name: "mem", .. }))
    {
        properties.push(scratch("mem"));
    }
    for &(index, suffix) in loads {
        let operand = u8::try_from(index).expect("a small operand index");
        match operands.iter_mut().find(|spec| {
            matches!(spec, OperandSpec::ReadRegister { operand: number, .. } if *number == operand)
        }) {
            Some(spec) => *spec = OperandSpec::ReadState { operand },
            // Expression operands were already variadic.
            None => operands.push(OperandSpec::ReadState { operand }),
        }
        if let Some(bits) = load_bits(suffix) {
            let address = DIRECT_ADDRESSES[index];
            operands.push(OperandSpec::Address {
                name: address,
                bits,
                kind: AddressKind::Plain,
            });
            properties.push(scratch(address));
        }
    }
    Opcode::define(
        name,
        None,
        info.traits,
        ControlFlow::None,
        operands,
        properties,
    )
}

/// The instruction a name made on demand spells, defined on first use (Python's
/// `fp80_call.lookup` for the home forms and `fp80_expression.lookup_direct_input`).
pub fn lookup(name: &str) -> Option<Opcode> {
    if let Some(drained) = name.strip_suffix(HOME_SUFFIX) {
        let drained = Opcode::by_name(drained)?;
        return home_opcode(drained);
    }
    let (original, layout) = name.split_once(DIRECT_SUFFIX)?;
    let original = Opcode::by_name(original)?;
    let fields = original.info().properties();
    if !["a", "b", "cw", "trunc_cw"]
        .iter()
        .all(|wanted| fields.iter().any(|field| field.name == *wanted))
    {
        return None;
    }
    let mut loads = Vec::new();
    for word in layout.split('_') {
        let mut characters = word.chars();
        let (Some(index), Some(suffix), None) =
            (characters.next(), characters.next(), characters.next())
        else {
            return None;
        };
        if !('1'..='8').contains(&index) || !matches!(suffix, 's' | 'l' | 't' | 'z' | '1') {
            return None;
        }
        loads.push((index as usize - '0' as usize, suffix));
    }
    if loads.windows(2).any(|pair| pair[0].0 >= pair[1].0) {
        return None;
    }
    Some(direct_input_opcode(original, &loads))
}
