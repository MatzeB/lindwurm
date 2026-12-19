//! Shrink reads from the vector constant pool after memory folding (Python's
//! `x86/constant_broadcasts.py`).
use crate::bytes::ByteString;
use crate::hash::HashMap;
use crate::ir::OperationId;
use crate::llvm_ir;
use crate::mir::{Context, MIFunction, OperationProperties};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::features::{FeatureAVX2, FeatureAVX512, FeatureVLX, Features};
use crate::x86::instructions::*;
use crate::x86::legalize::{float_pool_line, pool_entry_name, vector_pool_line};
use crate::x86::operands::{AddressTarget, PropValue, Relocation};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::support::{assigned_register, retarget_opcode};
use crate::x86::registers::Register;

/// The EVEX forms that differ from the full-width ones only in the size and spelling of their
/// memory operand. In particular, several floating-point broadcast forms add an implicit MXCSR
/// operand and cannot be substituted after allocation.
fn embedded_broadcast(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        VPADDDZrm => VPADDDZrmb,
        VPADDQZrm => VPADDQZrmb,
        VPSUBDZrm => VPSUBDZrmb,
        VPSUBQZrm => VPSUBQZrmb,
        VPANDDZrm => VPANDDZrmb,
        VPANDQZrm => VPANDQZrmb,
        VPORDZrm => VPORDZrmb,
        VPORQZrm => VPORQZrmb,
        VPXORDZrm => VPXORDZrmb,
        VPXORQZrm => VPXORQZrmb,
        VPMULLDZrm => VPMULLDZrmb,
        VPMINSDZrm => VPMINSDZrmb,
        VPMINUDZrm => VPMINUDZrmb,
        VPMAXSDZrm => VPMAXSDZrmb,
        VPMAXUDZrm => VPMAXUDZrmb,
        // Compares and bit tests into a mask register.
        VPCMPDZrmi => VPCMPDZrmbi,
        VPCMPDZ256rmi => VPCMPDZ256rmbi,
        VPCMPQZrmi => VPCMPQZrmbi,
        VPCMPQZ256rmi => VPCMPQZ256rmbi,
        VPCMPUDZrmi => VPCMPUDZrmbi,
        VPCMPUDZ256rmi => VPCMPUDZ256rmbi,
        VPCMPUQZrmi => VPCMPUQZrmbi,
        VPCMPUQZ256rmi => VPCMPUQZ256rmbi,
        VPTESTMDZrm => VPTESTMDZrmb,
        VPTESTMDZ256rm => VPTESTMDZ256rmb,
        VPTESTMQZrm => VPTESTMQZrmb,
        VPTESTMQZ256rm => VPTESTMQZ256rmb,
        VPTESTNMDZrm => VPTESTNMDZrmb,
        VPTESTNMDZ256rm => VPTESTNMDZ256rmb,
        VPTESTNMQZrm => VPTESTNMQZrmb,
        VPTESTNMQZ256rm => VPTESTNMQZ256rmb,
        _ => return None,
    })
}

/// The name and the 64-bit lanes of a pool entry that is a vector of 4 or 8 of them.
fn pool_vector(line: &str) -> Option<(ByteString, Vec<u64>)> {
    let rest = line.trim_start().strip_prefix('@')?;
    let (name, rest) = match rest.strip_prefix('"') {
        Some(quoted) => quoted.split_once('"')?,
        None => rest.split_once([' ', '='])?,
    };
    let (_, rest) = rest.split_once(" constant <")?;
    let (count, rest) = rest.split_once(" x i64> <")?;
    let (lanes, _) = rest.split_once('>')?;
    let lanes = lanes
        .split(',')
        .map(|lane| {
            let number: i64 = lane.trim().strip_prefix("i64 ")?.parse().ok()?;
            Some(number as u64)
        })
        .collect::<Option<Vec<u64>>>()?;
    (matches!(lanes.len(), 4 | 8) && count.parse() == Ok(lanes.len()))
        .then(|| (ByteString::from(name), lanes))
}

/// The smallest useful broadcast width and bit pattern of a pool vector.
fn splat_period(lanes: &[u64]) -> Option<(u32, u128)> {
    if lanes.iter().any(|&lane| lane != lanes[0]) {
        return lanes
            .chunks(2)
            .all(|pair| pair == &lanes[..2])
            .then(|| (128, u128::from(lanes[1]) << 64 | u128::from(lanes[0])));
    }
    let low = lanes[0] & 0xFFFF_FFFF;
    Some(if lanes[0] >> 32 == low {
        (32, u128::from(low))
    } else {
        (64, u128::from(lanes[0]))
    })
}

fn can_write(opcode: Opcode, register: Register) -> bool {
    opcode.info().operands().iter().any(|spec| {
        matches!(spec, OperandSpec::WriteRegister { name: "dst", constraint: Constraint::Class(class), .. }
            if class.contains(register))
    })
}

fn wide_broadcast(
    old: Opcode,
    period: u32,
    register: Register,
    features: &Features,
) -> Option<Opcode> {
    if old == VMOVUPSZrm {
        let opcode = match period {
            32 => VPBROADCASTDZrm,
            64 => VPBROADCASTQZrm,
            _ => VBROADCASTI32X4Zrm,
        };
        return can_write(opcode, register).then_some(opcode);
    }
    // Without AVX2 the same scalar encodings can use AVX floating-point broadcasts.
    let opcode = match (period, features.contains(FeatureAVX2)) {
        (32, true) => VPBROADCASTDYrm,
        (64, true) => VPBROADCASTQYrm,
        (32, false) => VBROADCASTSSYrm,
        (64, false) => VBROADCASTSDYrm,
        _ => VBROADCASTF128rm,
    };
    if can_write(opcode, register) {
        return Some(opcode);
    }
    // The allocation class of the original load may be wider than its current encoding. Consult
    // the generated VEX/EVEX pairs for the scalar broadcasts, and use the same 128-bit bytes with
    // the integer form where LLVM names the EVEX instruction differently.
    let (evex, required): (Opcode, &[_]) = if opcode == VBROADCASTF128rm {
        (VBROADCASTI32X4Z256rm, &[FeatureAVX512, FeatureVLX])
    } else {
        let &(_, evex, required) = EVEX_FORMS.iter().find(|&&(vex, ..)| vex == opcode)?;
        (evex, required)
    };
    (required.iter().all(|&feature| features.contains(feature)) && can_write(evex, register))
        .then_some(evex)
}

/// Intern `bits` in the pool of `function`, as a `float`, a `double` or two i64; the symbol.
fn pool_entry(
    function: &mut MIFunction,
    data: Option<&llvm_ir::Module>,
    width: u32,
    bits: u128,
) -> ByteString {
    let kind = if width == 128 { 'v' } else { 'f' };
    let name = pool_entry_name(
        &function.name,
        &format!("{kind}{width}.{bits:0w$x}", w = (width / 4) as usize),
        |name| data.is_some_and(|data| data.named_global(name).is_some()),
    );
    // The pool is LLVM IR, which spells the name as the printer does.
    let spelled = crate::mir_print::format_name(&name);
    let prefix = format!("@{spelled} =");
    let pool = function.constant_pool.get_or_insert_with(String::new);
    if !pool
        .lines()
        .any(|line| line.trim_start().starts_with(&prefix))
    {
        if !pool.is_empty() {
            pool.push('\n');
        }
        pool.push_str(&if width == 128 {
            vector_pool_line(&spelled, &[bits as u64, (bits >> 64) as u64])
        } else {
            float_pool_line(&spelled, width, bits)
        });
    }
    name
}

fn broadcast(
    cx: &mut Context,
    function: &mut MIFunction,
    data: Option<&llvm_ir::Module>,
    operation: OperationId,
    entries: &HashMap<ByteString, (u32, u128)>,
    features: &Features,
) -> bool {
    let Some(old) = opcode_of(cx, operation) else {
        return false;
    };
    let embedded = embedded_broadcast(old);
    if embedded.is_none() && !matches!(old, VMOVUPSYrm | VMOVUPSZrm) {
        return false;
    }
    let field = if embedded.is_some() { "src2" } else { "src" };
    let Some(PropValue::Mem(source)) =
        crate::x86::extension_analysis::property(cx, operation, field)
    else {
        return false;
    };
    let Some(address) = &source.address else {
        return false;
    };
    let AddressTarget::Symbol(symbol) = &address.target else {
        return false;
    };
    if address.relocation != Relocation::RipRel
        || address.offset != 0
        || source.base != -1
        || source.index != -1
        || source.segment.is_some()
    {
        return false;
    }
    let Some(&(mut period, mut bits)) = entries.get(symbol) else {
        return false;
    };
    let mut source = source.clone();
    let opcode = match embedded {
        None => {
            let result = cx.operation(operation).results()[1];
            let Some(register) = assigned_register(cx, result) else {
                return false;
            };
            let Some(opcode) = wide_broadcast(old, period, register, features) else {
                return false;
            };
            opcode
        }
        Some(opcode) => {
            let size = opcode
                .info()
                .operands()
                .iter()
                .find_map(|spec| match *spec {
                    OperandSpec::Address {
                        name: "src2", bits, ..
                    } => u32::try_from(bits).ok(),
                    _ => None,
                })
                .expect("a sized memory operand");
            if size < period {
                return false;
            }
            if size > period {
                bits |= bits << period;
                period = size;
            }
            opcode
        }
    };
    let name = pool_entry(function, data, period, bits);
    source.address.as_mut().expect("the pool's address").target = AddressTarget::Symbol(name);
    retarget_opcode(cx, operation, opcode);
    let position = opcode
        .info()
        .properties()
        .iter()
        .position(|property| property.name == field)
        .expect("the address");
    cx.properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .fields_mut()[position] = PropValue::Mem(source);
    true
}

/// Keep folds and register assignments while reducing constant-pool reads.
///
/// Dword periods also cover byte and word splats without the byte/word broadcasts' extra shuffle
/// on some targets.
pub fn shrink_vector_constant_reads(
    cx: &mut Context,
    function: &mut MIFunction,
    data: Option<&llvm_ir::Module>,
    policy: &X86Policy,
) {
    let Some(pool) = &function.constant_pool else {
        return;
    };
    let entries: HashMap<ByteString, (u32, u128)> = pool
        .lines()
        .filter_map(|line| {
            let (name, lanes) = pool_vector(line)?;
            Some((name, splat_period(&lanes)?))
        })
        .collect();
    if entries.is_empty() {
        return;
    }
    let mut changed = false;
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            changed |= broadcast(cx, function, data, operation, &entries, &policy.features);
        }
    }
    if changed {
        crate::x86::emit::data::prune_constant_pool(cx, function);
    }
}
