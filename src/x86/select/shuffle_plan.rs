//! The instructions of a shuffle plan (Python's `_emit_shuffle` and `_PlanEmitter` in
//! `x86/isel/_isel_vectors.py`).
use super::address::AddressMatch;
use super::fold::Fold;
use super::vectors::{vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureAVX, FeatureSSE3, FeatureVLX};
use crate::x86::instructions::*;
use crate::x86::registers::{CLS_VR256, CLS_VR512, sub_xmm};
use crate::x86::shuffle_plan::{Plan, Step, StepOp, Words, dword_permutation, operands};

/// A register and a memory form.
type Forms = (Opcode, Opcode);

/// The 128-bit instructions of a step: its register and memory form (`Selector::form()` gives the
/// wider ones), and those of the floating-point domain where it has them.
struct StepForm {
    forms: Forms,
    floating: Option<Forms>,
}

const fn step_form(register: Opcode, memory: Opcode) -> StepForm {
    StepForm {
        forms: (register, memory),
        floating: None,
    }
}

const fn step_forms(forms: Forms, floating: Forms) -> StepForm {
    StepForm {
        forms,
        floating: Some(floating),
    }
}

const PSHUFD: StepForm = step_forms((PSHUFDri, PSHUFDmi), (VPERMILPSri, VPERMILPSmi));
const SHUFPS: StepForm = step_form(SHUFPSrri, SHUFPSrmi);

/// The form of a step that is one instruction of two registers, in their order.
fn unpack_form(op: StepOp) -> Option<StepForm> {
    Some(match op {
        StepOp::PunpckLow(8) => step_form(PUNPCKLBWrr, PUNPCKLBWrm),
        StepOp::PunpckHigh(8) => step_form(PUNPCKHBWrr, PUNPCKHBWrm),
        StepOp::PunpckLow(16) => step_form(PUNPCKLWDrr, PUNPCKLWDrm),
        StepOp::PunpckHigh(16) => step_form(PUNPCKHWDrr, PUNPCKHWDrm),
        StepOp::PunpckLow(32) => step_forms((PUNPCKLDQrr, PUNPCKLDQrm), (UNPCKLPSrr, UNPCKLPSrm)),
        StepOp::PunpckHigh(32) => step_forms((PUNPCKHDQrr, PUNPCKHDQrm), (UNPCKHPSrr, UNPCKHPSrm)),
        StepOp::PunpckLow(_) => step_forms((PUNPCKLQDQrr, PUNPCKLQDQrm), (UNPCKLPDrr, UNPCKLPDrm)),
        StepOp::PunpckHigh(_) => step_forms((PUNPCKHQDQrr, PUNPCKHQDQrm), (UNPCKHPDrr, UNPCKHPDrm)),
        _ => return None,
    })
}

/// That of one of two registers with an immediate after them.
fn immediate_form(op: StepOp) -> Option<StepForm> {
    Some(match op {
        StepOp::Shufps => SHUFPS,
        StepOp::Shufpd => step_form(SHUFPDrri, SHUFPDrmi),
        StepOp::Palignr => step_form(PALIGNRrri, PALIGNRrmi),
        StepOp::Pblendw => step_form(PBLENDWrri, PBLENDWrmi),
        StepOp::Blend => step_forms((VPBLENDDrri, VPBLENDDrmi), (BLENDPSrri, BLENDPSrmi)),
        _ => return None,
    })
}

/// That of one of one register and an immediate.
fn unary_form(op: StepOp) -> Option<StepForm> {
    Some(match op {
        StepOp::Pshufd => PSHUFD,
        StepOp::Pshuflw => step_form(PSHUFLWri, PSHUFLWmi),
        StepOp::Pshufhw => step_form(PSHUFHWri, PSHUFHWmi),
        _ => return None,
    })
}

/// The register and memory forms of the instruction `name`, by their endings.
fn form_pair(name: &str, register: &str, memory: &str) -> Result<Forms> {
    let form = |ending: &str| {
        let name = format!("{name}{ending}");
        Opcode::by_name(&name).ok_or_else(|| format!("no instruction {name}"))
    };
    Ok((form(register)?, form(memory)?))
}

/// What an instruction of a plan reads.
#[derive(Clone, Copy)]
enum Read<'p> {
    Plan(&'p Plan),
    Value(ValueId),
}

impl<'p, T: AsRef<Plan>> From<&'p T> for Read<'p> {
    fn from(plan: &'p T) -> Self {
        Self::Plan(plan.as_ref())
    }
}

/// The instructions of a shuffle plan of `inputs`, each step once (`done`), in the registers that
/// are being selected for. `floating` picks the forms of the floating-point domain. An input that
/// one instruction of the plan reads as its last operand (`foldable`) and that is a load comes
/// from memory.
struct PlanEmitter<'p> {
    block: BlockId,
    instruction: OperationId,
    inputs: [ValueId; 2],
    floating: bool,
    foldable: [bool; 2],
    done: HashMap<&'p Plan, ValueId>,
}

impl Selector<'_> {
    /// The instructions of `plan` for the shuffle `instruction` of `inputs`.
    pub(super) fn emit_shuffle(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        plan: &Plan,
        inputs: [ValueId; 2],
    ) -> Result<Selected> {
        let ty = matchers::value_type(self.cx, inputs[0]);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let mut reads = [0; 2];
        let mut seen = vec![plan];
        let mut next = 0;
        while let Some(&step) = seen.get(next) {
            next += 1;
            let twice = matches!(step, Plan::Step(step) if dword_permutation(step).is_some());
            for operand in operands(step).take(if twice { 1 } else { 2 }) {
                if let Plan::Source(index) = **operand {
                    reads[index] += 1;
                } else if !seen.contains(&&**operand) {
                    seen.push(operand);
                }
            }
        }
        let whole = vector_bits(&ty)? == self.register_bits();
        let mut emitter = PlanEmitter {
            block,
            instruction,
            inputs,
            floating: matches!(element, LlvmType::Float | LlvmType::Double),
            foldable: reads.map(|count| whole && count == 1),
            done: HashMap::default(),
        };
        let result = emitter.emit(self, plan)?;
        Ok(self.selected_or_forward(result))
    }

    /// The lanes of a whole vector register.
    fn lane_bits(&mut self, words: &Words) -> Result<ValueId> {
        let size = self.register_bits();
        self.constant_words(words, size)
    }

    /// The letters of an EVEX instruction's register width.
    fn evex_kind(&self) -> &'static str {
        match self.register_bits() {
            512 => "Z",
            256 => "Z256",
            _ => "Z128",
        }
    }
}

/// `width`-bit lanes put together.
fn lane_words(lanes: impl Iterator<Item = usize>, width: u32) -> Words {
    let mut words = [0; 4];
    for (k, lane) in lanes.enumerate() {
        let bit = k * width as usize;
        words[bit / 128] |= (lane as u128) << (bit % 128);
    }
    words
}

impl<'p> PlanEmitter<'p> {
    fn emit(&mut self, s: &mut Selector, plan: &'p Plan) -> Result<ValueId> {
        if let Plan::Source(index) = *plan {
            return Ok(self.inputs[index]);
        }
        if let Some(&known) = self.done.get(plan) {
            return Ok(known);
        }
        let result = self.emit_step(s, plan)?;
        self.done.insert(plan, result);
        Ok(result)
    }

    fn emit_step(&mut self, s: &mut Selector, plan: &'p Plan) -> Result<ValueId> {
        match plan {
            Plan::Source(_) => unreachable!("emitted as the input it is"),
            Plan::Halves {
                first,
                second,
                halves,
            } => {
                // Bit 3 of each selector zeroes its half.
                let mut selectors = halves.map(|half| half.map_or(8, i128::from));
                let forms = if self.floating {
                    (VPERM2F128rri, VPERM2F128rmi)
                } else {
                    (VPERM2I128rri, VPERM2I128rmi)
                };
                let (mut first, mut second) = (first, second);
                if self.loads(s, first)? && !self.loads(s, second)? {
                    (first, second) = (second, first);
                    selectors = selectors.map(|half| if half == 8 { 8 } else { half ^ 2 });
                }
                let immediate = selectors[0] | selectors[1] << 4;
                self.instruction_of(s, forms, &[first.into(), second.into()], Some(immediate))
            }
            Plan::Permute {
                source,
                width: 64,
                lanes,
            } => {
                let letter = if self.floating { "PD" } else { "Q" };
                let kind = if s.zmm { "Z" } else { "Y" };
                let immediate = lanes[..4]
                    .iter()
                    .enumerate()
                    .map(|(k, lane)| i128::from(lane.unwrap_or(k as u8) & 3) << (2 * k))
                    .sum();
                let forms = form_pair(&format!("VPERM{letter}{kind}"), "ri", "mi")?;
                self.instruction_of(s, forms, &[source.into()], Some(immediate))
            }
            Plan::Permute { source, lanes, .. } => {
                let lanes = lanes
                    .iter()
                    .enumerate()
                    .map(|(k, lane)| lane.map_or(k, usize::from) & 7);
                let indices = s.lane_bits(&lane_words(lanes, 32))?;
                let forms = if self.floating {
                    (VPERMPSYrr, VPERMPSYrm)
                } else {
                    (VPERMDYrr, VPERMDYrm)
                };
                self.instruction_of(s, forms, &[Read::Value(indices), source.into()], None)
            }
            Plan::Table {
                first,
                second,
                width,
                lanes,
            } => self.table(s, first, second.as_deref(), *width, lanes),
            Plan::Splat { source, width } => self.splat(s, source, *width),
            Plan::Step(step) => self.step(s, step),
        }
    }

    /// The lanes the plan names, undefined ones in place, by the vector of their indices:
    /// `vpermb`, `vpermw`, `vpermd` or `vpermq` of one register, `vpermt2b`, ..., `vpermt2q` of
    /// two, the `ps` and `pd` forms for floating-point lanes.
    fn table(
        &mut self,
        s: &mut Selector,
        first: &'p Plan,
        second: Option<&'p Plan>,
        width: u32,
        lanes: &[Option<u8>],
    ) -> Result<ValueId> {
        let count = lanes.len();
        let (mut first, mut second, mut swap) = (first, second, 0);
        if let Some(other) = second
            && !self.loads(s, other)?
            && self.loads(s, first)?
        {
            (first, second, swap) = (other, Some(first), count);
        }
        let span = if second.is_none() { count } else { 2 * count };
        let indices = lanes
            .iter()
            .enumerate()
            .map(|(k, lane)| lane.map_or(k, |lane| usize::from(lane) ^ swap) % span);
        let indices = Read::Value(s.lane_bits(&lane_words(indices, width))?);
        let letter = match (width, self.floating) {
            (32, true) => "PS",
            (_, true) => "PD",
            (8, _) => "B",
            (16, _) => "W",
            (32, _) => "D",
            _ => "Q",
        };
        let kind = s.evex_kind();
        let Some(second) = second else {
            let forms = form_pair(&format!("VPERM{letter}{kind}"), "rr", "rm")?;
            return self.instruction_of(s, forms, &[indices, Read::Plan(first)], None);
        };
        let forms = form_pair(&format!("VPERMT2{letter}{kind}"), "rr", "rm")?;
        self.instruction_of(
            s,
            forms,
            &[Read::Plan(first), indices, Read::Plan(second)],
            None,
        )
    }

    fn splat(&mut self, s: &mut Selector, source: &'p Plan, width: u32) -> Result<ValueId> {
        let source = [Read::Plan(source)];
        let wide = s.ymm || s.zmm;
        if width == 64 && !wide {
            return self.instruction_of(s, (MOVDDUPrr, MOVDDUPrm), &source, None);
        }
        let name = match (width, self.floating) {
            (8, _) => "VPBROADCASTB",
            (16, _) => "VPBROADCASTW",
            (32, false) => "VPBROADCASTD",
            (32, true) => "VBROADCASTSS",
            (_, false) => "VPBROADCASTQ",
            (_, true) => "VBROADCASTSD",
        };
        let kind = match (s.zmm, s.ymm) {
            (true, _) => "Z",
            (_, true) => "Y",
            _ => "",
        };
        let forms = form_pair(&format!("{name}{kind}"), "rr", "rm")?;
        let result = self.instruction_of(s, forms, &source, None)?;
        let operation = matchers::defining_op(s.cx, result).expect("an instruction");
        if wide && crate::x86::extension_analysis::opcode_of(s.cx, operation) == Some(forms.0) {
            // The XMM register at the bottom of the source.
            let mut constraint = ClassConstraint::new(if s.zmm { CLS_VR512 } else { CLS_VR256 });
            constraint.subregister = Some(sub_xmm);
            s.cx.properties_mut::<OperationProperties>(operation)
                .expect("MIR properties")
                .operand_constraints[0] = Some(Type::Class(constraint));
        }
        Ok(result)
    }

    fn step(&mut self, s: &mut Selector, plan: &'p Step) -> Result<ValueId> {
        let op = plan.op;
        let (mut first, mut second) = (&*plan.first, &*plan.second);
        let mut immediate = i128::from(plan.immediate);
        let size = s.register_bits();
        let avx = s.policy.features.contains(FeatureAVX);
        if op == StepOp::PunpckLow(64)
            && first == second
            && self.floating
            && size == 128
            && s.policy.features.contains(FeatureSSE3)
        {
            // Its operand is not tied, unlike that of `unpcklpd`.
            return self.instruction_of(s, (MOVDDUPrr, MOVDDUPrm), &[Read::Plan(first)], None);
        }
        // Without VEX the step ties its first operand.
        if let Some(dwords) = dword_permutation(plan)
            && (self.loads(s, first)? || (!self.floating && !avx))
        {
            return self.form(s, &PSHUFD, &[Read::Plan(first)], Some(dwords.into()));
        }
        if let Some(form) = unpack_form(op) {
            return self.form(s, &form, &[Read::Plan(first), Read::Plan(second)], None);
        }
        if op == StepOp::Pshufd && self.floating && avx && !self.loads(s, first)? {
            // Shorter than `vpermilps`, whose memory form has one operand.
            return self.form(s, &SHUFPS, &[Read::Plan(first); 2], Some(immediate));
        }
        if let Some(form) = unary_form(op) {
            return self.form(s, &form, &[Read::Plan(first)], Some(immediate));
        }
        if matches!(op, StepOp::Blend | StepOp::Pblendw)
            && self.loads(s, first)?
            && !self.loads(s, second)?
        {
            (first, second) = (second, first);
            immediate ^= if op == StepOp::Blend {
                (1 << (size / 32)) - 1
            } else {
                0xFF
            };
        }
        let both = [Read::Plan(first), Read::Plan(second)];
        if op == StepOp::Pblendw && self.floating {
            // Whole dwords; the immediate of `blendps` does not repeat.
            let dwords: i128 = (0..4).map(|k| (immediate >> (2 * k) & 1) << k).sum();
            let immediate = (0..size / 32).step_by(4).map(|shift| dwords << shift).sum();
            return self.vector_op(s, (BLENDPSrri, BLENDPSrmi), &both, Some(immediate));
        }
        if let Some(form) = immediate_form(op) {
            return self.form(s, &form, &both, Some(immediate));
        }
        match op {
            StepOp::Insertps => {
                // From memory it reads one dword, not a lane of 16 bytes.
                let into = self.emit(s, first)?;
                let lane = self.emit(s, second)?;
                s.vector_binary_imm(self.block, INSERTPSrri, into, lane, immediate)
            }
            StepOp::Align => {
                let kind = if s.zmm { "Z" } else { "Z256" };
                let name = if immediate % 2 == 0 {
                    immediate /= 2;
                    "VALIGNQ"
                } else {
                    "VALIGND"
                };
                let forms = form_pair(&format!("{name}{kind}"), "rri", "rmi")?;
                self.instruction_of(s, forms, &both, Some(immediate))
            }
            StepOp::Shuf128 => {
                let forms = if self.floating {
                    (VSHUFF64X2Zrri, VSHUFF64X2Zrmi)
                } else {
                    (VSHUFI64X2Zrri, VSHUFI64X2Zrmi)
                };
                self.instruction_of(s, forms, &both, Some(immediate))
            }
            StepOp::Permilps => {
                let control = s.lane_bits(&plan.control)?;
                let value = self.emit(s, first)?;
                s.vector_binary(self.block, VPERMILPSrr, value, control)
            }
            StepOp::Select => self.select(s, first, second, &plan.control),
            StepOp::Pshufb | StepOp::PshufbOr => {
                let control = s.lane_bits(&plan.control)?;
                let value = self.emit(s, first)?;
                let result = s.vector_binary(self.block, PSHUFBrr, value, control)?;
                if op == StepOp::Pshufb {
                    return Ok(result);
                }
                let control = s.lane_bits(&plan.second_control)?;
                let value = self.emit(s, second)?;
                let other = s.vector_binary(self.block, PSHUFBrr, value, control)?;
                s.vector_binary(self.block, PORrr, result, other)
            }
            _ => unreachable!("a step with a form"),
        }
    }

    /// The bits of `second` where `control` has them set, else those of `first`: `vpternlogq`, or
    /// `vpblendvb` without AVX-512VL.
    fn select(
        &mut self,
        s: &mut Selector,
        first: &'p Plan,
        second: &'p Plan,
        control: &Words,
    ) -> Result<ValueId> {
        if !s.zmm && !s.policy.features.contains(FeatureVLX) {
            let opcode = if s.ymm { VPBLENDVBYrrr } else { VPBLENDVBrrr };
            let control = Read::Value(s.lane_bits(control)?);
            let reads = [Read::Plan(first), Read::Plan(second), control];
            return self.instruction_of(s, (opcode, opcode), &reads, None);
        }
        let (mut first, mut second, mut control) = (first, second, *control);
        if self.loads(s, first)? && !self.loads(s, second)? {
            (first, second) = (second, first);
            control = control.map(|word| !word);
        }
        let forms = form_pair(&format!("VPTERNLOGQ{}", s.evex_kind()), "rri", "rmi")?;
        let control = Read::Value(s.lane_bits(&control)?);
        let reads = [Read::Plan(first), control, Read::Plan(second)];
        self.instruction_of(s, forms, &reads, Some(0xB8))
    }

    fn form(
        &mut self,
        s: &mut Selector,
        form: &StepForm,
        reads: &[Read<'p>],
        immediate: Option<i128>,
    ) -> Result<ValueId> {
        // `vpermilps` needs AVX.
        let forms = form
            .floating
            .filter(|forms| {
                self.floating && (forms.0 != VPERMILPSri || s.policy.features.contains(FeatureAVX))
            })
            .unwrap_or(form.forms);
        self.vector_op(s, forms, reads, immediate)
    }

    fn vector_op(
        &mut self,
        s: &mut Selector,
        forms: Forms,
        reads: &[Read<'p>],
        immediate: Option<i128>,
    ) -> Result<ValueId> {
        let forms = (s.form(forms.0)?, s.form(forms.1)?);
        self.instruction_of(s, forms, reads, immediate)
    }

    fn loads(&self, s: &mut Selector, plan: &Plan) -> Result<bool> {
        Ok(self.load(s, plan)?.is_some())
    }

    /// The load that the last operand `plan` of an instruction can be.
    fn load(&self, s: &mut Selector, plan: &Plan) -> Result<Option<(OperationId, AddressMatch)>> {
        let Plan::Source(index) = *plan else {
            return Ok(None);
        };
        if !self.foldable[index] {
            return Ok(None);
        }
        let fold = Fold {
            hoist_consumer: Some(self.instruction),
            ..Fold::default()
        };
        s.foldable_vector_load_with(self.inputs[index], &fold)
    }

    /// The register form of `forms` with the values of `reads` and then `immediate`, or the memory
    /// form where the last one is a load that folds.
    fn instruction_of(
        &mut self,
        s: &mut Selector,
        forms: Forms,
        reads: &[Read<'p>],
        immediate: Option<i128>,
    ) -> Result<ValueId> {
        let (&last, others) = reads.split_last().expect("an operand");
        let mut registers = Vec::new();
        for &read in others {
            registers.push(self.value(s, read)?);
        }
        let found = match last {
            Read::Plan(plan) => self.load(s, plan)?,
            Read::Value(_) => None,
        };
        let opcode = if found.is_some() {
            forms.1
        } else {
            registers.push(self.value(s, last)?);
            forms.0
        };
        let unnumbered = opcode.info().operands().iter().any(|o| o.name() == "src");
        let name = |number: usize| {
            if unnumbered {
                "src".to_string()
            } else {
                format!("src{number}")
            }
        };
        let mut builder = MachineBuilder::new(opcode, self.block);
        if let Some(immediate) = immediate {
            builder = builder.imm(&format!("src{}", reads.len() + 1), immediate);
        }
        for (number, &value) in registers.iter().enumerate() {
            builder = builder.reg(&name(number + 1), s.vector_input(value));
        }
        let Some((load, address)) = found else {
            return Ok(s.build(builder)?.result("dst"));
        };
        let state = s.state_input(load);
        let builder = builder.state(Input::Later(state));
        let builder = s.with_address(builder, &name(reads.len()), &address, false)?;
        let built = s.build(builder)?;
        let state = built.state().expect("the memory form's state");
        s.map_state(load, Selected::Value(state));
        Ok(built.result("dst"))
    }

    fn value(&mut self, s: &mut Selector, read: Read<'p>) -> Result<ValueId> {
        match read {
            Read::Plan(plan) => self.emit(s, plan),
            Read::Value(value) => Ok(value),
        }
    }
}
