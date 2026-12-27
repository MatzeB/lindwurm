//! Parsing the properties of x86 machine instructions: bare values in the order of the
//! instruction's layout (`x86/operands.rs`, Python's `x86/parse.py`).
use super::*;
use crate::x86::inline_asm::gpr_subregister;
use crate::x86::instructions::{AddressKind, Opcode, PropKind, traits};
use crate::x86::operands::{
    AddressProps, AddressTarget, CondCode, ConstantAddress, PropValue, Relocation, Segment,
};
use crate::x86::operands::{AsmOperand, AsmOperandKind, AsmOperands};
use crate::x86::registers::{RegisterUnits, UNIT_LIMBS};

impl Parser<'_> {
    fn call_probe(&mut self, opcode: Opcode, properties: &mut OperationProperties) -> Result<bool> {
        if !self.eat_word("pseudo_probe") {
            return Ok(false);
        }
        if !crate::mir::pseudo_probe::probed_call(opcode) {
            return Err(self.error("only a call or a jump to a function has a pseudo probe"));
        }
        self.expect('=')?;
        properties.set_call_probe(Some(self.pseudo_probe()?));
        Ok(true)
    }

    /// `[value, ...]` for an instruction with properties, then optionally `probabilities=(...)`;
    /// an instruction without may still have `[probabilities=(...)]`. The successor
    /// probabilities, which are the block's, come back apart.
    pub(super) fn machine_properties(
        &mut self,
        opcode: Opcode,
    ) -> Result<(OperationProperties, Probabilities)> {
        let info = opcode.info();
        let layout = info.properties();
        let mut properties = OperationProperties::machine(opcode);
        if layout.is_empty() {
            let mut probabilities = None;
            if self.eat('[') {
                if !self.call_probe(opcode, &mut properties)? || self.eat(',') {
                    probabilities = Some((
                        self.machine_probabilities(opcode)?,
                        self.machine_profiled()?,
                    ));
                }
                self.expect(']')?;
            }
            return Ok((properties, probabilities));
        }
        let mut successors = None;
        if layout.iter().all(|f| f.kind == PropKind::TrapSlots) && !self.is('[') {
            // A trap with nothing folded has no brackets.
            return Ok((properties, None));
        }
        if !self.eat('[') {
            return Err(self.error(format!(
                "expected '[' before the properties of x.{}; x86 properties are written \
                 '[value, ...]' ahead of the operands",
                info.name
            )));
        }
        // The select hints come last and are written by name.
        for (position, field) in layout.iter().enumerate() {
            if field.kind.is_hint() {
                continue;
            }
            if position != 0 {
                self.expect(',')?;
            }
            properties.fields_mut()[position] = self.property_value(field.kind)?;
        }
        if self.eat(',') {
            if layout.iter().any(|field| field.kind.is_hint()) {
                // A conditional move's select hints: `probabilities=(...)` and optionally
                // `profiled=true`, then optionally `unpredictable=true`.
                let mut unpredictable = self.eat_word("unpredictable");
                if !unpredictable {
                    if !self.eat_word("probabilities") {
                        return Err(self.error(
                            "expected 'probabilities=(...)' or 'unpredictable=true' after the \
                             properties",
                        ));
                    }
                    self.expect('=')?;
                    let probabilities = self.probability_tuple()?;
                    if probabilities.len() != 2 {
                        return Err(self.error("a conditional move's probabilities are two"));
                    }
                    let mut profiled = false;
                    if self.eat(',') {
                        if self.eat_word("profiled") {
                            self.expect_true("profiled")?;
                            profiled = true;
                            unpredictable = self.eat(',');
                        } else {
                            unpredictable = true;
                        }
                        if unpredictable && !self.eat_word("unpredictable") {
                            return Err(
                                self.error("expected 'profiled=true' or 'unpredictable=true'")
                            );
                        }
                    }
                    let (hint, hint_profiled) =
                        crate::x86::operands::select_hints_mut(properties.fields_mut())
                            .expect("a layout with select hints");
                    *hint = Some(probabilities);
                    *hint_profiled = profiled;
                }
                if unpredictable {
                    self.expect_true("unpredictable")?;
                    *crate::x86::operands::unpredictable_mut(properties.fields_mut())
                        .expect("a layout with select hints") = true;
                }
            } else if !self.call_probe(opcode, &mut properties)? || self.eat(',') {
                successors = Some((
                    self.machine_probabilities(opcode)?,
                    self.machine_profiled()?,
                ));
            }
        }
        self.expect(']')?;
        Ok((properties, successors))
    }
    /// `=true` after the hint `name`.
    fn expect_true(&mut self, name: &str) -> Result<()> {
        self.expect('=')?;
        if !self.eat_word("true") {
            return Err(self.error(format!("expected '{name}=true'")));
        }
        Ok(())
    }
    /// `, profiled=true` after the probabilities: they are the branch's own profile weights.
    fn machine_profiled(&mut self) -> Result<bool> {
        if !self.eat(',') {
            return Ok(false);
        }
        if !self.eat_word("profiled") {
            return Err(self.error("expected 'profiled=true' after the probabilities"));
        }
        self.expect('=')?;
        if !self.eat_word("true") {
            return Err(self.error("expected 'profiled=true' after the probabilities"));
        }
        Ok(true)
    }
    fn machine_probabilities(&mut self, opcode: Opcode) -> Result<Vec<u32>> {
        if !opcode.info().has_trait(traits::TERMINATOR) {
            return Err(self.error("successor probabilities require a terminator"));
        }
        if !self.eat_word("probabilities") {
            return Err(self.error("expected 'probabilities=(...)' after the properties"));
        }
        self.expect('=')?;
        self.probability_tuple()
    }
    /// The `(...)` of `probabilities=(...)`.
    fn probability_tuple(&mut self) -> Result<Vec<u32>> {
        let DataValue::Tuple(values) = self.data(0)? else {
            return Err(self.error("probabilities require a tuple"));
        };
        values
            .into_iter()
            .map(|value| {
                let DataValue::Number(text) = value else {
                    return Err(self.error("probabilities must be unsigned integers"));
                };
                unsigned(&text)
                    .and_then(|n| u32::try_from(n).ok())
                    .ok_or_else(|| self.error("probability does not fit u32"))
            })
            .collect()
    }
    fn i128(&mut self) -> Result<i128> {
        let text = self.name()?;
        let (negative, digits) = match text.strip_prefix('-') {
            Some(rest) => (true, rest),
            None => (false, text.strip_prefix('+').unwrap_or(&text)),
        };
        let magnitude = match digits.strip_prefix("0x") {
            Some(hex) => i128::from_str_radix(hex, 16),
            None => digits.parse(),
        }
        .map_err(|_| self.error("expected an integer"))?;
        Ok(if negative { -magnitude } else { magnitude })
    }
    fn is_number(&self) -> bool {
        matches!(&self.token().kind, Kind::Word(w) if numeric(w))
    }
    fn property_value(&mut self, kind: PropKind) -> Result<PropValue> {
        Ok(match kind {
            PropKind::Int => PropValue::Int(self.i128()?),
            PropKind::IntOrAddress if self.is_number() => PropValue::Int(self.i128()?),
            PropKind::IntOrAddress | PropKind::ConstantAddress => {
                PropValue::Address(self.constant_address()?)
            }
            PropKind::Address(kind) => PropValue::Mem(self.address(kind)?),
            PropKind::CondCode => {
                if !self.eat('$') {
                    return Err(self.error("expected an x86 condition code such as '$x.sign'"));
                }
                let name = self.name()?;
                let code = name.strip_prefix("x.").and_then(CondCode::from_name);
                PropValue::Cond(code.ok_or_else(|| {
                    self.error("expected an x86 condition code such as '$x.sign'")
                })?)
            }
            PropKind::Clobbers => PropValue::Clobbers(self.register_units()?),
            PropKind::Template => PropValue::Template(self.quoted_bytes()?),
            PropKind::Asm => PropValue::Asm(self.asm_operands()?),
            PropKind::TrapSlots => {
                // `2: stack, 3: stack.0`
                let mut slots = Vec::new();
                loop {
                    let position = self.i128()?;
                    self.expect(':')?;
                    let name = self.name_bytes()?;
                    slots.push((
                        usize::try_from(position).map_err(|_| self.error("a position"))?,
                        name,
                    ));
                    if !self.eat(',') {
                        break;
                    }
                }
                PropValue::TrapSlots(slots)
            }
            PropKind::Probabilities | PropKind::Profiled | PropKind::Unpredictable => {
                return Err(self.error("select hints are written by name"));
            }
        })
    }
    /// `("r1", "o1:32", "i3:32"), ties=(1: 1)`: the operands of an inline assembly template.
    fn asm_operands(&mut self) -> Result<AsmOperands> {
        let mut asm = AsmOperands::default();
        self.expect('(')?;
        while !self.eat(')') {
            let text = self.quoted_bytes()?;
            let malformed =
                || self.error(format!("malformed inline asm operand '{}'", text.escaped()));
            // `([romifasl])(-?\d+)(?::(\d+)(?::(.*))?)?`, the detail a flag output's condition or a
            // symbol, whose bytes it keeps.
            let colon = |from: usize| {
                text[from..]
                    .iter()
                    .position(|&b| b == b':')
                    .map(|n| from + n)
            };
            let (head, detail) = match colon(0).and_then(|first| colon(first + 1)) {
                Some(second) => (&text[..second], Some(&text[second + 1..])),
                None => (&text[..], None),
            };
            let head = std::str::from_utf8(head).map_err(|_| malformed())?;
            let kind = head
                .chars()
                .next()
                .and_then(AsmOperandKind::from_letter)
                .ok_or_else(malformed)?;
            let (index, bits) = match head[1..].split_once(':') {
                Some((index, bits)) => (index, Some(bits)),
                None => (&head[1..], None),
            };
            let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
            let long_memory = kind == AsmOperandKind::Memory && index.is_empty();
            let index = if long_memory { "-1" } else { index };
            if !digits(index.strip_prefix('-').unwrap_or(index)) || !bits.is_none_or(digits) {
                return Err(malformed());
            }
            let index = index.parse().map_err(|_| malformed())?;
            let bits = bits
                .map(|bits| bits.parse().map_err(|_| malformed()))
                .transpose()?;
            let mut entry = AsmOperand::new(kind, index, bits.unwrap_or(0));
            if entry.is_direct_register() && detail != Some(b"m") {
                // The legacy spelling always included a width. `finish_inline_asm` discards it
                // when the register constraint already implies the same view.
                entry = AsmOperand::register(kind, index, bits.and_then(gpr_subregister));
            } else if bits.is_none() {
                return Err(malformed());
            }
            match (kind, detail) {
                (AsmOperandKind::Operand, Some(b"m")) if bits.is_some() => {
                    entry.memory_allowed = true
                }
                (AsmOperandKind::Memory, Some(_)) if long_memory => {}
                (AsmOperandKind::FlagOutput, Some(detail)) => {
                    let condition: u8 = std::str::from_utf8(detail)
                        .ok()
                        .and_then(|detail| detail.parse().ok())
                        .ok_or_else(malformed)?;
                    if condition >= 16 {
                        return Err(self.error(format!(
                            "invalid inline asm hardware condition {}",
                            detail.escaped()
                        )));
                    }
                    entry.condition = Some(crate::x86::operands::CondCode(condition));
                }
                (AsmOperandKind::Symbol, Some(detail)) if !detail.is_empty() => {
                    entry.symbol = Some(detail.into());
                }
                (AsmOperandKind::FlagOutput | AsmOperandKind::Symbol, _) | (_, Some(_)) => {
                    return Err(malformed());
                }
                _ => {}
            }
            if kind == AsmOperandKind::Memory {
                let frame = if let Some(frame) = detail.filter(|f| !f.is_empty()) {
                    std::str::from_utf8(frame)
                        .ok()
                        .and_then(|s| s.parse().ok())
                        .ok_or_else(malformed)?
                } else {
                    -1
                };
                let address = if long_memory {
                    self.address(AddressKind::Plain)?
                } else {
                    let mut address = AddressProps::new(AddressKind::Plain);
                    address.base = index.try_into().map_err(|_| malformed())?;
                    address
                };
                entry = AsmOperand::memory(entry.bits, address);
                entry.index = frame;
            }
            asm.entries.push(entry);
            if !self.eat(',') {
                self.expect(')')?;
                break;
            }
        }
        let ties_follow = self.is(',')
            && matches!(&self.tokens.get(self.pos + 1).map(|t| &t.kind), Some(Kind::Word(w)) if w == "ties");
        if ties_follow {
            self.expect(',')?;
            self.eat_word("ties");
            self.expect('=')?;
            self.expect('(')?;
            while !self.eat(')') {
                let operand = self.i64()?;
                self.expect(':')?;
                let result = self.i64()?;
                asm.ties.push((operand, result));
                if !self.eat(',') {
                    self.expect(')')?;
                    break;
                }
            }
        }
        let intel_follows = self.is(',')
            && matches!(&self.tokens.get(self.pos + 1).map(|t| &t.kind), Some(Kind::Word(w)) if w == "intel");
        if intel_follows {
            self.expect(',')?;
            self.eat_word("intel");
            asm.intel_dialect = true;
        }
        Ok(asm)
    }
    fn register_units(&mut self) -> Result<RegisterUnits> {
        let text = self.name()?;
        let digits = text.strip_prefix("0x").unwrap_or(&text);
        let invalid = || self.error("expected a register unit mask");
        if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(invalid());
        }
        let mut units = RegisterUnits::EMPTY;
        // Sixteen hex digits to a limb, from the right.
        for (limb, chunk) in digits.as_bytes().rchunks(16).enumerate() {
            if limb >= UNIT_LIMBS {
                if chunk.iter().any(|&b| b != b'0') {
                    return Err(invalid());
                }
                continue;
            }
            let text = std::str::from_utf8(chunk).expect("hexadecimal digits");
            units.0[limb] = u64::from_str_radix(text, 16).map_err(|_| invalid())?;
        }
        Ok(units)
    }
    /// `@bar@PLT`, `@arr@RIPREL +28`, `jt(2)`, a frame slot name, or a bare offset.
    fn constant_address(&mut self) -> Result<ConstantAddress> {
        if self.is_number() {
            return Ok(ConstantAddress::offset(self.i64()?));
        }
        let global = self.eat('@');
        let mut name = self.name_bytes()?;
        // The scanner takes `a+4` as one word; identifiers do not hold signs, so it is `a +4`.
        let mut attached_offset = None;
        if let Some(sign) = name
            .iter()
            .skip(1)
            .position(|&c| c == b'+' || c == b'-')
            .map(|i| i + 1)
            && let Ok(offset) = name[sign..].parse_ascii::<i64>()
        {
            attached_offset = Some(offset);
            name.truncate(sign);
        }
        let mut target = AddressTarget::Symbol(name.clone());
        if !global && name.as_bytes() == b"jt" && self.eat('(') {
            target = AddressTarget::JumpTable(self.u64()? as usize);
            self.expect(')')?;
        } else if !global {
            // Bare names refer to frame slots.
            target = AddressTarget::FrameSlot(name);
        }
        let mut relocation = if matches!(target, AddressTarget::FrameSlot(_)) {
            Relocation::StackAddress
        } else {
            Relocation::Absolute
        };
        if self.eat('@') {
            let name = self.name()?;
            let found = Relocation::from_name(&name)
                .ok_or_else(|| self.error(format!("unknown relocation '{name}'")))?;
            // A frame slot is always STACK_ADDRESS, whatever was written.
            if !matches!(target, AddressTarget::FrameSlot(_)) {
                relocation = found;
            }
        }
        let offset = if let Some(offset) = attached_offset {
            offset
        } else if self.is_number() {
            self.i64()?
        } else {
            0
        };
        Ok(ConstantAddress {
            offset,
            relocation,
            target,
        })
    }
    fn operand_index(&mut self) -> Result<Option<i32>> {
        if let Kind::Word(w) = &self.token().kind
            && let Some(digits) = w.strip_prefix('#')
        {
            let index = digits
                .parse()
                .map_err(|_| self.error("expected an operand index"))?;
            self.bump();
            return Ok(Some(index));
        }
        Ok(None)
    }
    /// `12345(#1,#2,4)`: the constant part, then base, index and scale, with a segment in front:
    /// `$x.segment.fs:@x@TPOFF`.
    fn address(&mut self, kind: AddressKind) -> Result<AddressProps> {
        let mut address = AddressProps::new(kind);
        if self.eat('$') {
            let name = self.name()?;
            address.segment = name.strip_prefix("x.segment.").and_then(Segment::from_name);
            if address.segment.is_none() {
                return Err(self.error("expected an x86 segment constant such as '$x.segment.fs'"));
            }
            self.expect(':')?;
        }
        if !self.is('(') {
            address.address = Some(self.constant_address()?);
        }
        if self.eat('(') {
            if let Some(base) = self.operand_index()? {
                address.base = base;
            }
            if self.eat(',') {
                address.index = self
                    .operand_index()?
                    .ok_or_else(|| self.error("expected an index operand"))?;
                if self.eat(',') {
                    let multiplier = self.u64()?;
                    if !multiplier.is_power_of_two() {
                        return Err(
                            self.error(format!("address scale {multiplier} is not a power of two"))
                        );
                    }
                    address.scale = multiplier.trailing_zeros() as u8;
                }
            }
            self.expect(')')?;
        }
        Ok(address)
    }
}
