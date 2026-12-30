//! The module's data as assembler directives (Python `x86/emit_data.py`) and the pool of a
//! function's constants.
//!
//! Public API:
//! * [`GlobalNames`]: the symbol names of one LLVM module's globals ([`GlobalNames::new`]; unnamed
//!   globals are called `__unnamed_N` as LLVM does), with `symbol(value)`.
//! * [`emit_globals`]: Python `x86_emit_globals` for a whole module: variables, aliases and
//!   ifuncs, directives of the declarations, and the footer when asked.
//! * [`emit_constant_pool`]: the pool text of a function (LLVM global definitions, one per line)
//!   as data, after the function (no footer); it adds the pool's symbols to `names`.
//! * [`prune_constant_pool`]: drop the pool entries no final address refers to.
use crate::bytes::{ByteStrExt, ByteString, Piece, Raw};
use crate::hash::{HashMap, HashSet};
use crate::{bformat, bwrite};
use std::fmt::Write;

use num_bigint::BigInt;
use num_traits::{Signed, ToPrimitive, Zero};

use crate::asm_emit::elf_sections::{
    DirectiveOptions, ElfSections, PoolFunction, SectionComdat, SectionKind, SectionSymbol,
    is_constant_expr,
};
use crate::asm_emit::format::{ASCII_ESCAPES, asm_string, emit_module_footer};
use crate::asm_emit::format::{
    AssemblyFormat, StructorSections, SymbolNames, block_address_assembly_label, fill_name,
    fill_size, quoted, symbol_directives,
};
use crate::llvm_ir::{
    ComdatSelectionKind, Constant, DataLayout, FunctionId, GlobalId, Linkage, Module as IrModule,
    ModuleItem, Opcode, OperandId, Type, TypeTable, ValueId, ValueKind, Visibility,
};
use crate::llvm_print::ValuePrinter;

type Result<T> = std::result::Result<T, String>;

fn ir_err<E: std::fmt::Debug>(error: E) -> String {
    format!("{error:?}")
}

fn directive_for(size: u64) -> Option<&'static str> {
    match size {
        1 => Some(".byte"),
        2 => Some(".short"),
        4 => Some(".long"),
        8 => Some(".quad"),
        _ => None,
    }
}

fn bit_length_minus_one(alignment: u64) -> u32 {
    63 - alignment.max(1).leading_zeros()
}

/// `plus - minus + offset`: what a relocation can express.
#[derive(Clone, Debug, Default, PartialEq)]
struct Relocatable {
    plus: Option<ByteString>,
    minus: Option<ByteString>,
    offset: BigInt,
}

impl Relocatable {
    fn number(offset: BigInt) -> Self {
        Self {
            plus: None,
            minus: None,
            offset,
        }
    }
    fn symbolic(&self) -> bool {
        self.plus.is_some() || self.minus.is_some()
    }
    fn add(mut self, offset: &BigInt) -> Self {
        self.offset += offset;
        self
    }
    /// `self + other` or, with `sign` -1, `self - other`.
    fn combine(&self, other: &Relocatable, sign: i32) -> Result<Relocatable> {
        let (other_plus, other_minus) = if sign > 0 {
            (&other.plus, &other.minus)
        } else {
            (&other.minus, &other.plus)
        };
        let mut plus: Vec<&ByteString> = [&self.plus, other_plus].into_iter().flatten().collect();
        let mut minus: Vec<&ByteString> =
            [&self.minus, other_minus].into_iter().flatten().collect();
        for symbol in plus.clone() {
            if let Some(position) = minus.iter().position(|m| *m == symbol)
                && let Some(at) = plus.iter().position(|p| *p == symbol)
            {
                plus.remove(at);
                minus.remove(position);
            }
        }
        if plus.len() > 1 || minus.len() > 1 {
            return Err("more than one address in a relocation".into());
        }
        let offset = if sign > 0 {
            &self.offset + &other.offset
        } else {
            &self.offset - &other.offset
        };
        Ok(Relocatable {
            plus: plus.first().map(|s| (*s).clone()),
            minus: minus.first().map(|s| (*s).clone()),
            offset,
        })
    }
}

impl Piece for Relocatable {
    fn put(&self, out: &mut ByteString) {
        match &self.plus {
            Some(plus) => out.push_bytes(plus),
            None => out.push('0'),
        }
        if let Some(minus) = &self.minus {
            out.push('-');
            out.push_bytes(minus);
        }
        if self.offset.is_positive() {
            let _ = write!(out, "+{}", self.offset);
        } else if self.offset.is_negative() {
            let _ = write!(out, "{}", self.offset);
        }
    }
}

/// The symbol names of the globals of one LLVM module.
#[derive(Debug, Default, Clone)]
pub struct GlobalNames {
    /// Name by name, as Python's `symbol_names`.
    pub symbols: SymbolNames,
    /// The names of the unnamed globals (`__unnamed_N`).
    pub unnamed: HashMap<ValueId, ByteString>,
}

/// The values of the globals (functions, variables, aliases, ifuncs) in module order.
pub fn global_values(ir: &IrModule) -> Vec<ValueId> {
    let mut values = Vec::new();
    for item in ir.items() {
        let value = match item {
            ModuleItem::Function(id) => ir.function(*id).map(|f| f.value),
            ModuleItem::Global(id) => ir.global(*id).map(|g| g.value),
            ModuleItem::IndirectSymbol(id) => ir.indirect_symbol(*id).map(|s| s.value),
            _ => continue,
        };
        if let Ok(value) = value {
            values.push(value);
        }
    }
    values
}

fn value_linkage(ir: &IrModule, value: ValueId) -> Linkage {
    match ir.value(value).map(|v| v.kind) {
        Ok(ValueKind::Global(id)) => ir
            .global(id)
            .map(|g| g.properties().linkage)
            .unwrap_or_default(),
        Ok(ValueKind::Function(id)) => ir
            .function(id)
            .map(|f| f.properties().linkage)
            .unwrap_or_default(),
        Ok(ValueKind::IndirectSymbol(id)) => ir
            .indirect_symbol(id)
            .map(|s| s.properties.linkage)
            .unwrap_or_default(),
        _ => Linkage::External,
    }
}

impl GlobalNames {
    /// Python `name_unnamed_globals` and `x86_symbol_names` over a module's globals.
    pub fn new(ir: &IrModule, format: &AssemblyFormat) -> Self {
        let values = global_values(ir);
        let named: Vec<(ValueId, ByteString)> = values
            .iter()
            .map(|&v| (v, ir.name(v).ok().flatten().unwrap_or_default().into()))
            .collect();
        let strings: Vec<ByteString> = named.iter().map(|(_, n)| n.clone()).collect();
        let renamed = crate::asm_emit::format::name_unnamed_globals(&strings);
        let mut unnamed = HashMap::default();
        for ((value, old), new) in named.iter().zip(&renamed) {
            if old.is_empty() {
                unnamed.insert(*value, new.clone());
            }
        }
        let symbols = SymbolNames::new(
            format,
            values
                .iter()
                .zip(&renamed)
                .map(|(&v, n)| (n.as_bytes(), value_linkage(ir, v))),
        );
        Self { symbols, unnamed }
    }

    /// The (unmangled) name of a global value.
    pub fn name(&self, ir: &IrModule, value: ValueId) -> ByteString {
        match ir.name(value) {
            Ok(Some(name)) if !name.is_empty() => name.into(),
            _ => self.unnamed.get(&value).cloned().unwrap_or_default(),
        }
    }

    /// The assembly symbol of a global value.
    pub fn symbol(&self, ir: &IrModule, format: &AssemblyFormat, value: ValueId) -> ByteString {
        let name = self.name(ir, value);
        match self.symbols.names.get(&name) {
            Some(symbol) => symbol.clone(),
            None => format.symbol_name(&name, value_linkage(ir, value)),
        }
    }
}

struct Evaluator<'a> {
    ir: &'a IrModule,
    layout: &'a DataLayout,
    names: &'a GlobalNames,
    format: &'a AssemblyFormat,
    printer: Option<ValuePrinter<'a>>,
}

impl<'a> Evaluator<'a> {
    fn operand(&self, operand: OperandId) -> Result<ValueId> {
        self.ir
            .operand(operand)
            .map_err(ir_err)?
            .value
            .ok_or_else(|| "broken operand link".to_string())
    }

    fn operands(&self, value: ValueId) -> Result<Vec<ValueId>> {
        let value = self.ir.value(value).map_err(ir_err)?;
        let Some(constant) = value.constant() else {
            return Ok(Vec::new());
        };
        constant
            .operands()
            .iter()
            .map(|&o| self.operand(o))
            .collect()
    }

    fn constant(&self, value: ValueId) -> Result<Option<&'a Constant>> {
        Ok(self.ir.value(value).map_err(ir_err)?.constant())
    }

    fn type_of(&self, value: ValueId) -> Result<&'a Type> {
        self.ir.value_type(value).map_err(ir_err)
    }

    fn is_zeros(&self, value: ValueId) -> Result<bool> {
        Ok(matches!(
            self.constant(value)?,
            Some(Constant::Null | Constant::Undef | Constant::Poison | Constant::ZeroInitializer)
        ))
    }

    /// `ty` of the module with its name resolved: only its top level, whose children may
    /// be in another table.
    fn resolve(&self, ty: &'a Type) -> Result<&'a Type> {
        Ok(self.resolve_in(self.ir.types(), ty)?.1)
    }

    /// `ty` of `types` with its name resolved, and the table it is in then.
    fn resolve_in(&self, types: &'a TypeTable, ty: &'a Type) -> Result<(&'a TypeTable, &'a Type)> {
        self.layout.resolve_named(types, ty).map_err(ir_err)
    }

    fn evaluate(&mut self, value: ValueId) -> Result<Relocatable> {
        if self.is_zeros(value)? {
            return Ok(Relocatable::default());
        }
        let v = self.ir.value(value).map_err(ir_err)?;
        match v.kind {
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_) => {
                return Ok(Relocatable {
                    plus: Some(self.names.symbol(self.ir, self.format, value)),
                    ..Default::default()
                });
            }
            _ => {}
        }
        let constant = v
            .constant()
            .ok_or("an initializer that is not a constant")?;
        match constant {
            Constant::Integer(integer) => Ok(Relocatable::number(integer.to_bigint())),
            Constant::Bool(b) => Ok(Relocatable::number(BigInt::from(*b as u8))),
            Constant::Floating(bits) => Ok(Relocatable::number(BigInt::from(*bits))),
            Constant::SymbolModifier { operand, .. } => {
                let operand = self.operand(*operand)?;
                self.evaluate(operand)
            }
            Constant::GetElementPtr { .. } => {
                let gep = crate::llvm_ir::decompose_gep_constant(self.ir, value, self.layout)
                    .map_err(ir_err)?;
                if !gep.terms.is_empty() {
                    return Err("getelementptr with variable indices in data".into());
                }
                Ok(self.evaluate(gep.base)?.add(&gep.constant.to_bigint()))
            }
            Constant::BlockAddress(_) => {
                if self.printer.is_none() {
                    self.printer = Some(ValuePrinter::new(self.ir).map_err(ir_err)?);
                }
                let symbol = self
                    .printer
                    .as_ref()
                    .unwrap()
                    .spelling(value)
                    .map_err(ir_err)?;
                let label = block_address_assembly_label(self.format, symbol.as_bytes())
                    .ok_or("a malformed blockaddress")?;
                Ok(Relocatable {
                    plus: Some(label),
                    ..Default::default()
                })
            }
            Constant::Cast { opcode, operand } => {
                let operand = self.operand(*operand)?;
                if *opcode == Opcode::Trunc {
                    let inner = self.evaluate(operand)?;
                    if !inner.symbolic() {
                        let bits = self
                            .layout
                            .store_size(self.ir.types(), self.ir.ty(v.ty))
                            .map_err(ir_err)?
                            * 8;
                        let mask = (BigInt::from(1) << bits) - 1;
                        return Ok(Relocatable::number(inner.offset & mask));
                    }
                    return Ok(inner);
                }
                if matches!(
                    opcode,
                    Opcode::BitCast
                        | Opcode::AddrSpaceCast
                        | Opcode::IntToPtr
                        | Opcode::PtrToInt
                        | Opcode::PtrToAddr
                ) {
                    return self.evaluate(operand);
                }
                Err(format!("Cannot emit a {} expression", opcode.as_str()))
            }
            Constant::Binary {
                opcode, operands, ..
            } => {
                let (left, right) = (self.operand(operands[0])?, self.operand(operands[1])?);
                let (left, right) = (self.evaluate(left)?, self.evaluate(right)?);
                match opcode {
                    Opcode::Add => left.combine(&right, 1),
                    Opcode::Sub => left.combine(&right, -1),
                    Opcode::Xor => {
                        if left.symbolic() || right.symbolic() {
                            return Err("xor of an address is not relocatable".into());
                        }
                        Ok(Relocatable::number(left.offset ^ right.offset))
                    }
                    _ => Err(format!("Cannot emit a {} expression", opcode.as_str())),
                }
            }
            Constant::VectorOperation {
                opcode: Opcode::ExtractElement,
                operands,
            } => {
                let vector = self.operand(operands[0])?;
                let index = self.operand(operands[1])?;
                let ty = self.resolve(self.type_of(vector)?)?;
                let Some(Constant::Integer(index)) = self.constant(index)? else {
                    return Err("extractelement with a variable index".into());
                };
                let index = index.to_usize().ok_or("bad index")?;
                let elements = self.elements(vector, ty)?;
                elements
                    .get(index)
                    .cloned()
                    .ok_or_else(|| "extractelement out of range".into())
            }
            Constant::VectorOperation { opcode, .. } => {
                Err(format!("Cannot emit a {} expression", opcode.as_str()))
            }
            other => Err(format!("Cannot emit initializer {other:?}")),
        }
    }

    /// The elements of a vector constant.
    fn elements(&mut self, value: ValueId, ty: &Type) -> Result<Vec<Relocatable>> {
        let Type::Vector { count, .. } = ty else {
            return Err("not a vector".into());
        };
        let count = *count as usize;
        if self.is_zeros(value)? {
            return Ok(vec![Relocatable::default(); count]);
        }
        match self.constant(value)? {
            Some(Constant::Aggregate(_)) => {
                let operands = self.operands(value)?;
                operands.into_iter().map(|e| self.evaluate(e)).collect()
            }
            Some(Constant::VectorOperation {
                opcode: Opcode::InsertElement,
                ..
            }) => {
                let operands = self.operands(value)?;
                let (vector, element, index) = (operands[0], operands[1], operands[2]);
                let Some(Constant::Integer(index)) = self.constant(index)? else {
                    return Err("insertelement with a variable index".into());
                };
                let index = index.to_usize().ok_or("bad index")?;
                let mut elements = self.elements(vector, ty)?;
                elements[index] = self.evaluate(element)?;
                Ok(elements)
            }
            Some(Constant::VectorOperation {
                opcode: Opcode::ShuffleVector,
                ..
            }) => {
                let operands = self.operands(value)?;
                let (first, second, mask) = (operands[0], operands[1], operands[2]);
                let first_type = self.resolve(self.type_of(first)?)?;
                let mut inputs = self.elements(first, first_type)?;
                inputs.extend(self.elements(second, first_type)?);
                let mask_type = self.resolve(self.type_of(mask)?)?;
                let mask_undef = matches!(
                    self.constant(mask)?,
                    Some(Constant::Undef | Constant::Poison)
                );
                let Type::Vector {
                    count: mask_count, ..
                } = mask_type
                else {
                    return Err("bad shuffle mask".into());
                };
                let picks = if mask_undef {
                    vec![Relocatable::number(BigInt::from(-1)); *mask_count as usize]
                } else {
                    self.elements_lenient(mask, mask_type)?
                };
                Ok(picks
                    .into_iter()
                    .map(|pick| {
                        if mask_undef || pick.offset.is_negative() {
                            Relocatable::default()
                        } else {
                            inputs
                                .get(pick.offset.to_usize().unwrap_or(usize::MAX))
                                .cloned()
                                .unwrap_or_default()
                        }
                    })
                    .collect())
            }
            Some(Constant::Cast {
                opcode:
                    Opcode::Trunc
                    | Opcode::BitCast
                    | Opcode::AddrSpaceCast
                    | Opcode::IntToPtr
                    | Opcode::PtrToInt
                    | Opcode::PtrToAddr,
                operand,
            }) => {
                let operand = self.operand(*operand)?;
                let operand_type = self.resolve(self.type_of(operand)?)?;
                if matches!(operand_type, Type::Vector { .. }) {
                    return self.elements(operand, operand_type);
                }
                Err("Cannot emit vector Cast".into())
            }
            Some(Constant::GetElementPtr { .. }) => {
                (0..count).map(|lane| self.gep_lane(value, lane)).collect()
            }
            other => Err(format!("Cannot emit vector {other:?}")),
        }
    }

    /// The integer in lane `lane` of an index operand, a vector's element or a scalar.
    fn lane_integer(&mut self, value: ValueId, lane: usize) -> Result<BigInt> {
        let ty = self.resolve(self.type_of(value)?)?;
        let relocatable = if matches!(ty, Type::Vector { .. }) {
            self.elements(value, ty)?.swap_remove(lane)
        } else {
            self.evaluate(value)?
        };
        if relocatable.symbolic() {
            return Err("an address as a getelementptr index".into());
        }
        Ok(relocatable.offset)
    }

    /// Lane `lane` of a vector `getelementptr`: the scalar one of each lane's base and indices.
    fn gep_lane(&mut self, value: ValueId, lane: usize) -> Result<Relocatable> {
        let Some(Constant::GetElementPtr { properties, .. }) = self.constant(value)? else {
            return Err("not a getelementptr".into());
        };
        let operands = self.operands(value)?;
        let result_type = self.type_of(value)?;
        let address_space = match result_type {
            Type::Vector { element, .. } => match self.ir.ty(*element) {
                Type::Pointer { address_space } => *address_space,
                _ => 0,
            },
            Type::Pointer { address_space } => *address_space,
            _ => 0,
        };
        let bits = self.layout.index_size_bits(address_space).map_err(ir_err)?;
        let base_type = self.resolve(self.type_of(operands[0])?)?;
        let base = if matches!(base_type, Type::Vector { .. }) {
            self.elements(operands[0], base_type)?.swap_remove(lane)
        } else {
            self.evaluate(operands[0])?
        };
        let (mut types, mut current) =
            (self.ir.types(), self.ir.ty(properties.source_element_type));
        let mut constant = BigInt::zero();
        for (position, &index) in operands[1..].iter().enumerate() {
            let literal = self.lane_integer(index, lane)?;
            let stride = if position == 0 {
                self.layout.alloc_size(types, current).map_err(ir_err)?
            } else {
                (types, current) = self.resolve_in(types, current)?;
                match current {
                    Type::Struct { fields, .. } => {
                        let field = literal.to_usize().ok_or("bad struct index")?;
                        constant += self
                            .layout
                            .struct_layout(types, current)
                            .map_err(ir_err)?
                            .field_offsets[field];
                        current = &types[*fields.get(field).ok_or("bad struct index")?];
                        continue;
                    }
                    Type::Array { element, .. }
                    | Type::Vector {
                        element,
                        scalable: false,
                        ..
                    } => {
                        current = &types[*element];
                        self.layout.alloc_size(types, current).map_err(ir_err)?
                    }
                    _ => return Err("bad getelementptr type".into()),
                }
            };
            constant += literal * BigInt::from(stride);
        }
        let modulus = BigInt::from(1) << bits;
        let mut wrapped = ((constant % &modulus) + &modulus) % &modulus;
        if wrapped >= (&modulus >> 1) {
            wrapped -= &modulus;
        }
        Ok(base.add(&wrapped))
    }

    fn elements_lenient(&mut self, value: ValueId, ty: &Type) -> Result<Vec<Relocatable>> {
        self.elements(value, ty)
    }
}

/// Writes constants as directives, keeping count of the bytes, and runs of zeros as one `.zero`.
struct DataWriter<'a, 'o> {
    out: &'o mut ByteString,
    eval: Evaluator<'a>,
    written: u64,
    zeros: u64,
}

impl<'a, 'o> DataWriter<'a, 'o> {
    fn new(out: &'o mut ByteString, eval: Evaluator<'a>) -> Self {
        Self {
            out,
            eval,
            written: 0,
            zeros: 0,
        }
    }

    fn add_zeros(&mut self, count: u64) {
        self.zeros += count;
        self.written += count;
    }

    fn flush(&mut self) {
        if self.zeros != 0 {
            writeln!(self.out, "\t.zero\t{}", self.zeros).unwrap();
            self.zeros = 0;
        }
    }

    fn directive(&mut self, text: &dyn Piece, size: u64) {
        self.flush();
        self.out.push('\t');
        text.put(self.out);
        self.out.push('\n');
        self.written += size;
    }

    fn finish(&mut self) {
        self.flush();
    }

    /// `size` little-endian bytes of `value`, in the widest directives.
    fn integer(&mut self, value: &BigInt, size: u64) {
        let mask = (BigInt::from(1) << (8 * size)) - 1;
        let value = value & &mask;
        if value.is_zero() {
            self.add_zeros(size);
            return;
        }
        if let Some(directive) = directive_for(size) {
            self.directive(&format!("{directive}\t{value}"), size);
            return;
        }
        let mut offset = 0;
        for chunk in [8u64, 4, 2, 1] {
            while size - offset >= chunk {
                let piece = (&value >> (8 * offset)) & ((BigInt::from(1) << (8 * chunk)) - 1);
                self.integer(&piece, chunk);
                offset += chunk;
            }
        }
    }

    fn scalar(&mut self, value: &Relocatable, types: &TypeTable, ty: &Type) -> Result<()> {
        let size = self.eval.layout.store_size(types, ty).map_err(ir_err)?;
        if !value.symbolic() {
            // The bits above an odd width are zero: what loads it relies on it.
            let bits = match ty {
                Type::Integer(bits) => u64::from(*bits),
                _ => 8 * size,
            };
            self.integer(&(&value.offset & ((BigInt::from(1) << bits) - 1)), size);
            return Ok(());
        }
        match directive_for(size) {
            Some(directive) if size >= 4 => {
                self.directive(&bformat!("{}\t{}", directive, *value), size);
                Ok(())
            }
            _ => Err(format!("No relocation for an address in {size} bytes")),
        }
    }

    /// `constant`, taking exactly the allocation size of `ty`.
    fn constant(&mut self, constant: ValueId, types: &'a TypeTable, ty: &'a Type) -> Result<()> {
        let (types, ty) = self.eval.resolve_in(types, ty)?;
        let layout = self.eval.layout;
        let size = layout.alloc_size(types, ty).map_err(ir_err)?;
        let start = self.written;
        let kind = self.eval.constant(constant)?;
        if self.eval.is_zeros(constant)? {
            self.add_zeros(size);
        } else if let Some(Constant::ByteString(data)) = kind {
            if data.iter().all(|&b| b == 0) {
                self.add_zeros(data.len() as u64);
            } else if data.last() == Some(&0) && !data[..data.len() - 1].contains(&0) {
                self.directive(
                    &format!(
                        ".asciz\t\"{}\"",
                        asm_string(&data[..data.len() - 1], ASCII_ESCAPES)
                    ),
                    data.len() as u64,
                );
            } else {
                self.directive(
                    &format!(".ascii\t\"{}\"", asm_string(data, ASCII_ESCAPES)),
                    data.len() as u64,
                );
            }
        } else {
            match ty {
                Type::Array { element, .. } => {
                    for item in self.eval.operands(constant)? {
                        self.constant(item, types, &types[*element])?;
                    }
                }
                Type::Struct { fields, .. } => {
                    let struct_layout = layout.struct_layout(types, ty).map_err(ir_err)?;
                    let items = self.eval.operands(constant)?;
                    for ((item, offset), field) in items
                        .into_iter()
                        .zip(&struct_layout.field_offsets)
                        .zip(fields)
                    {
                        self.add_zeros((start + offset).saturating_sub(self.written));
                        self.constant(item, types, &types[*field])?;
                    }
                }
                Type::Vector { element, .. } => {
                    // Elements are packed at their bit width, without the padding the
                    // allocation size would add: `<9 x i1>` takes two bytes.
                    let elements = self.eval.elements(constant, ty)?;
                    let element = &types[*element];
                    let width = layout.size_in_bits(types, element).map_err(ir_err)?;
                    if width == 8 * layout.store_size(types, element).map_err(ir_err)? {
                        for item in &elements {
                            self.scalar(item, types, element)?;
                        }
                    } else {
                        let mut bits = BigInt::zero();
                        for (index, item) in elements.iter().enumerate() {
                            if item.symbolic() {
                                return Err(format!(
                                    "No relocation for an address in {width} bits"
                                ));
                            }
                            let masked = &item.offset & ((BigInt::from(1) << width) - 1);
                            bits |= masked << (index as u64 * width);
                        }
                        let store = layout.store_size(types, ty).map_err(ir_err)?;
                        self.integer(&bits, store);
                    }
                }
                _ => {
                    let value = self.eval.evaluate(constant)?;
                    self.scalar(&value, types, ty)?;
                }
            }
        }
        // Padding up to the allocation size: an x86_fp80's six bytes, a struct's tail.
        self.add_zeros((start + size).saturating_sub(self.written));
        Ok(())
    }
}

fn holds_addresses(ev: &Evaluator, value: ValueId) -> Result<bool> {
    let v = ev.ir.value(value).map_err(ir_err)?;
    if matches!(
        v.kind,
        ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
    ) {
        return Ok(true);
    }
    match v.constant() {
        Some(Constant::SymbolModifier {
            kind: crate::llvm_ir::SymbolModifierKind::DsoLocalEquivalent,
            ..
        })
        | Some(Constant::GetElementPtr { .. })
        | Some(Constant::BlockAddress(_)) => Ok(true),
        Some(Constant::Aggregate(_)) => {
            for operand in ev.operands(value)? {
                if holds_addresses(ev, operand)? {
                    return Ok(true);
                }
            }
            Ok(false)
        }
        _ => Ok(false),
    }
}

fn all_zero(ev: &Evaluator, value: ValueId) -> Result<bool> {
    if ev.is_zeros(value)? {
        return Ok(true);
    }
    match ev.constant(value)? {
        Some(Constant::Integer(integer)) => Ok(integer.is_zero()),
        Some(Constant::Bool(b)) => Ok(!b),
        Some(Constant::Floating(bits)) => Ok(*bits == 0),
        Some(Constant::ByteString(data)) => Ok(data.iter().all(|&b| b == 0)),
        Some(Constant::Aggregate(_)) => {
            for operand in ev.operands(value)? {
                if !all_zero(ev, operand)? {
                    return Ok(false);
                }
            }
            Ok(true)
        }
        _ => Ok(false),
    }
}

/// Whether and how a constant needs relocation (Python `_Relocation`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
enum Relocation {
    None,
    Local,
    Dynamic,
}

struct Emitter<'a, 'o> {
    out: &'o mut ByteString,
    ir: &'a IrModule,
    layout: &'a DataLayout,
    names: &'a GlobalNames,
    format: &'a AssemblyFormat,
    /// The assembler identities of conflicting explicit ELF section declarations.
    unique_sections: HashMap<ByteString, usize>,
    /// The ELF section layout, when one is asked for.
    sections: Option<&'o mut ElfSections>,
    /// The function whose constant pool this is.
    pool_function: Option<&'a PoolFunction>,
    /// `-use-ctors`.
    use_ctors: bool,
}

impl<'a, 'o> Emitter<'a, 'o> {
    /// ELF's preferred alignment, also part of a string section's name (Python
    /// `_partitioned_alignment`).
    fn partitioned_alignment(&self, id: GlobalId) -> Result<u64> {
        let global = self.ir.global(id).map_err(ir_err)?;
        let value_type = self.ir.ty(global.value_type);
        let alignment = self
            .layout
            .abi_alignment(self.ir.types(), value_type)
            .map_err(ir_err)?;
        if let Some(explicit) = global.alignment.filter(|&a| a != 0) {
            return Ok(if global.properties().section.is_some() {
                explicit
            } else {
                alignment.max(explicit)
            });
        }
        let size = self
            .layout
            .alloc_size(self.ir.types(), value_type)
            .map_err(ir_err)?;
        Ok(if size > 16 {
            alignment.max(16)
        } else {
            alignment
        })
    }

    /// The element width of a NUL-terminated string without inner NULs, else 0 (Python
    /// `_string_entry_size`).
    fn string_entry_size(&self, id: GlobalId, initializer: ValueId) -> Result<u64> {
        let global = self.ir.global(id).map_err(ir_err)?;
        let Type::Array { count, element } = self.ir.ty(global.value_type) else {
            return Ok(0);
        };
        let (count, element) = (*count, *element);
        if count == 0 {
            return Ok(0);
        }
        let width = match self.ir.ty(element) {
            Type::Integer(bits @ (8 | 16 | 32)) => u64::from(*bits / 8),
            _ => return Ok(0),
        };
        let ev = self.evaluator();
        Ok(match ev.constant(initializer)? {
            Some(Constant::ByteString(data)) => {
                let terminated = data.last() == Some(&0) && !data[..data.len() - 1].contains(&0);
                if terminated { width } else { 0 }
            }
            Some(Constant::ZeroInitializer) if count == 1 => width,
            Some(Constant::Aggregate(_)) => {
                let elements = ev.operands(initializer)?;
                let integer = |value: ValueId| -> Result<Option<bool>> {
                    Ok(match ev.constant(value)? {
                        Some(Constant::Integer(integer)) => Some(integer.is_zero()),
                        _ => None,
                    })
                };
                let Some((&last, rest)) = elements.split_last() else {
                    return Ok(0);
                };
                let mut nonzero = true;
                for &item in rest {
                    if integer(item)? != Some(false) {
                        nonzero = false;
                        break;
                    }
                }
                if nonzero && integer(last)? == Some(true) {
                    width
                } else {
                    0
                }
            }
            _ => 0,
        })
    }

    /// Whether a global value is known to be in this DSO, as Python's `dso_local` (which
    /// includes what linkage and visibility imply).
    fn dso_local(&self, value: ValueId) -> bool {
        match self.ir.value(value).map(|v| v.kind) {
            Ok(ValueKind::Global(id)) => self.ir.global(id).is_ok_and(|g| {
                let p = g.properties();
                p.dso_local || p.implicit_dso_local()
            }),
            Ok(ValueKind::Function(id)) => self.ir.function(id).is_ok_and(|f| {
                let p = f.properties();
                p.dso_local || p.implicit_dso_local()
            }),
            Ok(ValueKind::IndirectSymbol(id)) => self.ir.indirect_symbol(id).is_ok_and(|s| {
                let p = &s.properties;
                p.dso_local
                    || p.linkage.is_local()
                    || p.visibility != Visibility::Default && p.linkage != Linkage::ExternWeak
            }),
            _ => false,
        }
    }

    fn is_global_value(&self, value: ValueId) -> bool {
        matches!(
            self.ir.value(value).map(|v| v.kind),
            Ok(ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_))
        )
    }

    /// The pointer under `ptrtoint`/`ptrtoaddr` and inbounds GEPs (Python
    /// `_pointer_integer_base`).
    fn pointer_integer_base(&self, value: ValueId) -> Result<Option<ValueId>> {
        let ev = self.evaluator();
        let Some(Constant::Cast {
            opcode: Opcode::PtrToInt | Opcode::PtrToAddr,
            operand,
        }) = ev.constant(value)?
        else {
            return Ok(None);
        };
        let mut base = ev.operand(*operand)?;
        while let Some(Constant::GetElementPtr {
            properties,
            operands,
        }) = ev.constant(base)?
            && properties.inbounds
            && !properties.ptr_add
            && let Some(&pointer) = operands.first()
        {
            base = ev.operand(pointer)?;
        }
        Ok(Some(base))
    }

    /// Python `_relocation_kind`.
    fn relocation_kind(&self, value: ValueId) -> Result<Relocation> {
        if self.is_global_value(value) {
            return Ok(Relocation::Dynamic);
        }
        let ev = self.evaluator();
        let Some(constant) = ev.constant(value)? else {
            return Ok(Relocation::None);
        };
        match constant {
            Constant::BlockAddress(_) => return Ok(Relocation::Dynamic),
            Constant::Binary {
                opcode: Opcode::Sub,
                operands,
                ..
            } => {
                let lhs = self.pointer_integer_base(ev.operand(operands[0])?)?;
                let rhs = self.pointer_integer_base(ev.operand(operands[1])?)?;
                let block_function = |value: Option<ValueId>| -> Result<Option<ValueId>> {
                    let Some(value) = value else {
                        return Ok(None);
                    };
                    Ok(match ev.constant(value)? {
                        Some(Constant::BlockAddress([function, _])) => Some(ev.operand(*function)?),
                        _ => None,
                    })
                };
                if let (Some(left), Some(right)) = (block_function(lhs)?, block_function(rhs)?)
                    && left == right
                {
                    return Ok(Relocation::None);
                }
                if let (Some(lhs), Some(rhs)) = (lhs, rhs)
                    && self.is_global_value(rhs)
                    && self.dso_local(rhs)
                {
                    let equivalent = matches!(
                        ev.constant(lhs)?,
                        Some(Constant::SymbolModifier {
                            kind: crate::llvm_ir::SymbolModifierKind::DsoLocalEquivalent,
                            ..
                        })
                    );
                    if equivalent || (self.is_global_value(lhs) && self.dso_local(lhs)) {
                        return Ok(Relocation::Local);
                    }
                }
            }
            _ => {}
        }
        if is_constant_expr(constant)
            || matches!(
                constant,
                Constant::Aggregate(_) | Constant::SymbolModifier { .. }
            )
        {
            let mut kind = Relocation::None;
            for operand in ev.operands(value)? {
                kind = kind.max(self.relocation_kind(operand)?);
            }
            return Ok(kind);
        }
        Ok(Relocation::None)
    }

    /// The section kind of a variable in the ELF section layout (Python
    /// `_partitioned_data_kind`).
    fn partitioned_data_kind(&self, id: GlobalId, initializer: ValueId) -> Result<SectionKind> {
        let global = self.ir.global(id).map_err(ir_err)?;
        let properties = global.properties();
        let nozero_bss = self.sections.as_ref().is_some_and(|s| s.options.nozero_bss);
        if properties.thread_local.is_some() {
            return Ok(if !nozero_bss && self.thread_local_bss(id, initializer)? {
                SectionKind::nobits(".tbss", "awT")
            } else {
                SectionKind::new(".tdata", "awT")
            });
        }
        if !global.constant {
            return Ok(
                if !nozero_bss
                    && properties.section.is_none()
                    && all_zero(&self.evaluator(), initializer)?
                {
                    SectionKind::nobits(".bss", "aw")
                } else {
                    SectionKind::new(".data", "aw")
                },
            );
        }
        // An address still needs relocation even when statically linked, so it cannot be in an
        // SHF_MERGE section.
        let relocation = self.relocation_kind(initializer)?;
        // As in `section`, keep potentially dynamic relocations in RELRO regardless of the
        // code's relocation model.
        if relocation == Relocation::Dynamic {
            return Ok(SectionKind::new(".data.rel.ro", "aw"));
        }
        if relocation == Relocation::None
            && properties.unnamed_addr == crate::llvm_ir::UnnamedAddr::Global
        {
            let width = self.string_entry_size(id, initializer)?;
            if width != 0 {
                let align = self.partitioned_alignment(id)?;
                return Ok(SectionKind::merged(
                    format!(".rodata.str{width}.{align}"),
                    "aMS",
                    width,
                ));
            }
            let size = self
                .layout
                .alloc_size(self.ir.types(), self.ir.ty(global.value_type))
                .map_err(ir_err)?;
            if matches!(size, 4 | 8 | 16 | 32) {
                return Ok(SectionKind::merged(
                    format!(".rodata.cst{size}"),
                    "aM",
                    size,
                ));
            }
        }
        Ok(SectionKind::new(".rodata", "a"))
    }

    /// The section directive of a variable in the ELF section layout (Python
    /// `_partitioned_data_section`); `pool` for an entry of a function's constant pool.
    fn partitioned_data_section(
        &mut self,
        id: GlobalId,
        initializer: ValueId,
        pool: bool,
    ) -> Result<ByteString> {
        let kind = self.partitioned_data_kind(id, initializer)?;
        let global = self.ir.global(id).map_err(ir_err)?;
        let mut explicit: Option<Vec<u8>> = global.properties().section.clone();
        if explicit.is_none() {
            let attribute: &[u8] = match &kind.name[..] {
                b".bss" => b"bss-section",
                b".data" => b"data-section",
                b".data.rel.ro" => b"relro-section",
                name if name.starts_with(b".rodata") => b"rodata-section",
                _ => b"",
            };
            if !attribute.is_empty() {
                for item in self.ir.global_attributes(id).map_err(ir_err)? {
                    if let crate::llvm_ir::Attribute::String {
                        name,
                        value: Some(value),
                    } = item
                        && name == attribute
                    {
                        explicit = Some(value.clone());
                        break;
                    }
                }
            }
        }
        let symbol = SectionSymbol {
            name: self.names.name(self.ir, global.value),
            linkage: global.properties().linkage,
        };
        let comdat = SectionComdat::of(self.ir, global.properties().comdat);
        let pool_function = if pool { self.pool_function } else { None };
        let sections = self
            .sections
            .as_deref_mut()
            .expect("the ELF section layout");
        if let Some(function) = pool_function {
            // Mergeable pool entries have no address identity. A non-mergeable pool for a
            // removable function follows its jump table's section.
            if kind.entry_size == 0 && (sections.options.functions || function.comdat.is_some()) {
                return Ok(sections.for_symbol(
                    &kind,
                    &function.symbol,
                    true,
                    None,
                    function.comdat.as_ref(),
                    None,
                    false,
                ));
            }
            return Ok(sections.directive(&kind, DirectiveOptions::default()));
        }
        let separate = sections.options.data && kind.entry_size == 0;
        Ok(sections.for_symbol(
            &kind,
            &symbol,
            separate,
            explicit.as_deref(),
            comdat.as_ref(),
            None,
            true,
        ))
    }

    /// The ELF section directive of a thread-local variable.
    fn elf_thread_local_section(&self, id: GlobalId, initializer: ValueId) -> Result<ByteString> {
        let global = self.ir.global(id).map_err(ir_err)?;
        let bss = self.thread_local_bss(id, initializer)?;
        let ty = if bss { "nobits" } else { "progbits" };
        let name: ByteString = match &global.properties().section {
            Some(explicit) => explicit.as_slice().into(),
            None if bss => ".tbss".into(),
            None => ".tdata".into(),
        };
        Ok(match self.comdat_group(global.properties().comdat) {
            None => bformat!(".section\t{},\"awT\",@{}", name, ty),
            Some(group) => bformat!(
                ".section\t{},\"awTG\",@{},{},comdat",
                name,
                ty,
                quoted(&group)
            ),
        })
    }

    /// Give conflicting ELF section declarations separate assembler identities.
    fn unique_explicit_sections(&self, items: &[ModuleItem]) -> Result<HashMap<ByteString, usize>> {
        // By section name in first appearance, each declaration with its flags and type.
        let mut sections: Vec<(ByteString, Vec<(ByteString, ByteString)>)> = Vec::new();
        for item in items {
            let ModuleItem::Global(id) = *item else {
                continue;
            };
            let global = self.ir.global(id).map_err(ir_err)?;
            let properties = global.properties();
            let Some(operand) = global.initializer else {
                continue;
            };
            let name = self.names.name(self.ir, global.value);
            if properties.section.is_none()
                || properties.section.as_deref() == Some(b"llvm.metadata")
                || name == "llvm.used"
                || name == "llvm.compiler.used"
                || matches!(
                    properties.linkage,
                    Linkage::Appending | Linkage::Common | Linkage::AvailableExternally
                )
            {
                continue;
            }
            let initializer = self.evaluator().operand(operand)?;
            let section = if properties.thread_local.is_some() {
                self.elf_thread_local_section(id, initializer)?
            } else {
                self.section(id, initializer)?
            };
            let (section_name, attributes) = section
                .split_once_slice(b",\"")
                .unwrap_or((section.as_bytes(), b""));
            let (flags, remainder) = attributes
                .split_once_slice(b"\",")
                .unwrap_or((attributes, b""));
            let kind = remainder.split_at_byte(b',').next().unwrap_or(b"");
            let key = bformat!("{},{}", Raw(flags), Raw(kind));
            let index = match sections.iter().position(|(n, _)| n == section_name) {
                Some(index) => index,
                None => {
                    sections.push((section_name.into(), Vec::new()));
                    sections.len() - 1
                }
            };
            let declarations = &mut sections[index].1;
            match declarations.iter_mut().find(|(s, _)| *s == section) {
                Some(entry) => entry.1 = key,
                None => declarations.push((section.clone(), key)),
            }
        }
        let mut unique = HashMap::default();
        for (_, declarations) in &sections {
            let kinds: HashSet<&ByteString> = declarations.iter().map(|(_, k)| k).collect();
            if kinds.len() > 1 {
                for (section, _) in declarations {
                    let number = unique.len() + 1;
                    unique.insert(section.clone(), number);
                }
            }
        }
        Ok(unique)
    }

    fn write_section(&mut self, section: &[u8]) {
        match self.unique_sections.get(section) {
            Some(number) => bwrite!(self.out, "{},unique,{}\n", Raw(section), number),
            None => bwrite!(self.out, "{}\n", Raw(section)),
        }
    }

    fn evaluator(&self) -> Evaluator<'a> {
        Evaluator {
            ir: self.ir,
            layout: self.layout,
            names: self.names,
            format: self.format,
            printer: None,
        }
    }

    fn comdat_group(&self, comdat: Option<crate::llvm_ir::ComdatId>) -> Option<ByteString> {
        let named = self.ir.named_comdat(comdat?).ok()?;
        if named.selection_kind == Some(ComdatSelectionKind::NoDeduplicate) {
            return None;
        }
        Some(named.name.as_bytes().into())
    }

    fn alignment(&self, id: GlobalId) -> Result<u64> {
        let global = self.ir.global(id).map_err(ir_err)?;
        match global.alignment {
            Some(alignment) if alignment != 0 => Ok(alignment),
            _ => self
                .layout
                .abi_alignment(self.ir.types(), self.ir.ty(global.value_type))
                .map_err(ir_err),
        }
    }

    fn section(&self, id: GlobalId, initializer: ValueId) -> Result<ByteString> {
        let global = self.ir.global(id).map_err(ir_err)?;
        let format = self.format;
        let ev = self.evaluator();
        let kind = if global.constant {
            // LLVM's Static rule assumes link-time resolution. A non-PIE can still need dynamic
            // relocations for shared-library symbols that cannot be copy-relocated. Keep the
            // patches together in RELRO to avoid text relocations and scattered copy-on-write
            // faults.
            if holds_addresses(&ev, initializer)? {
                "relro"
            } else {
                "constant"
            }
        } else if all_zero(&ev, initializer)? && format.bss_section.is_some() {
            "bss"
        } else {
            "data"
        };
        let comdat = global.properties().comdat;
        let group = if format.comdat_groups {
            self.comdat_group(comdat)
        } else {
            None
        };
        let (name, flags, ty): (ByteString, &str, &str);
        if let Some(explicit) = &global.properties().section {
            let section_name: ByteString = explicit.as_slice().into();
            if !format.comdat_groups {
                return Ok(bformat!(".section\t{}", section_name));
            }
            name = section_name;
            (flags, ty) = if kind == "constant" {
                ("a", "progbits")
            } else {
                ("aw", "progbits")
            };
        } else if group.is_some() {
            (name, flags, ty) = match kind {
                "constant" => (".rodata".into(), "a", "progbits"),
                "relro" => (".data.rel.ro".into(), "aw", "progbits"),
                "bss" => (".bss".into(), "aw", "nobits"),
                _ => (".data".into(), "aw", "progbits"),
            };
        } else {
            return Ok(match kind {
                "constant" => format.constant_section.into(),
                "relro" => format.relro_section.into(),
                "bss" => format.bss_section.unwrap_or(format.data_section).into(),
                _ => format.data_section.into(),
            });
        }
        Ok(match group {
            None => bformat!(".section\t{},\"{}\",@{}", name, flags, ty),
            Some(group) => bformat!(
                ".section\t{},\"{}G\",@{},{},comdat",
                name,
                flags,
                ty,
                quoted(&group)
            ),
        })
    }

    fn thread_local_bss(&self, id: GlobalId, initializer: ValueId) -> Result<bool> {
        let global = self.ir.global(id).map_err(ir_err)?;
        Ok(!global.constant
            && global.properties().section.is_none()
            && all_zero(&self.evaluator(), initializer)?)
    }

    fn declaration_directives(
        &self,
        symbol: &[u8],
        linkage: Linkage,
        visibility: Visibility,
    ) -> ByteString {
        let format = self.format;
        let mut directives = ByteString::new();
        match visibility {
            Visibility::Hidden => directives.push_bytes(&fill_name(format.hidden, symbol)),
            Visibility::Protected => {
                if let Some(protected) = format.protected {
                    directives.push_bytes(&fill_name(protected, symbol));
                }
            }
            Visibility::Default => {}
        }
        if linkage == Linkage::ExternWeak {
            directives.push_bytes(&fill_name(format.weak_reference, symbol));
        }
        directives
    }

    /// Python `_structor_key`: the global an entry of `llvm.global_ctors` or
    /// `llvm.global_dtors` is keyed to, under pointer casts, as LLVM's stripPointerCasts() finds
    /// it; None for `null` or another constant.
    fn structor_key(&self, mut key: ValueId) -> Result<Option<ValueId>> {
        let ev = self.evaluator();
        while let Some(Constant::Cast {
            opcode: Opcode::BitCast | Opcode::AddrSpaceCast,
            operand,
        }) = ev.constant(key)?
        {
            key = ev.operand(*operand)?;
        }
        let kind = self.ir.value(key).map_err(ir_err)?.kind;
        Ok(matches!(
            kind,
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
        )
        .then_some(key))
    }

    /// Python `_declaration_for_linker`, LLVM's isDeclarationForLinker(): `key` is only declared
    /// here, or is an `available_externally` copy that served optimization only; another object
    /// defines it. `declared` holds the functions only declared.
    fn declaration_for_linker(&self, key: ValueId, declared: &HashSet<FunctionId>) -> bool {
        if value_linkage(self.ir, key) == Linkage::AvailableExternally {
            return true;
        }
        match self.ir.value(key).map(|v| v.kind) {
            Ok(ValueKind::Global(id)) => self
                .ir
                .global(id)
                .is_ok_and(|global| global.initializer.is_none()),
            Ok(ValueKind::Function(id)) => declared.contains(&id),
            _ => false,
        }
    }

    /// Python `_emit_structors`: `llvm.global_ctors` and `llvm.global_dtors`, an array of
    /// `{ priority, function, key }`, written as LLVM's emitXXStructorList() does.
    ///
    /// The entries go in the order of their priorities, and a `null` function ends the list. An
    /// entry whose key, the third field, is a global is there for that global, usually the
    /// initializer of a variable in a comdat: if another object defines the key, it is left out,
    /// since the object that defines it runs it; else it goes to a section in the group of the
    /// key's symbol, so that the linker drops it with the copy of the key it drops, where the
    /// format has groups.
    fn emit_structors(
        &mut self,
        name: &[u8],
        initializer: ValueId,
        declared: &HashSet<FunctionId>,
    ) -> Result<()> {
        let ev = self.evaluator();
        if !matches!(ev.constant(initializer)?, Some(Constant::Aggregate(_))) {
            return Ok(());
        }
        let format = self.format;
        let constructors = name == b"llvm.global_ctors";
        // `-use-ctors`: the legacy `.ctors`/`.dtors` sections, run in reverse.
        let legacy = StructorSections {
            directive: if constructors {
                ".section\t.ctors{priority},\"aw\",@progbits"
            } else {
                ".section\t.dtors{priority},\"aw\",@progbits"
            },
            grouped: Some(if constructors {
                ".section\t.ctors{priority},\"awG\",@progbits,{group},comdat"
            } else {
                ".section\t.dtors{priority},\"awG\",@progbits,{group},comdat"
            }),
            priorities: true,
            legacy: true,
        };
        let sections = if self.use_ctors {
            Some(&legacy)
        } else if constructors {
            Some(&format.constructors)
        } else {
            format.destructors.as_ref()
        };
        let mut entries: Vec<(u64, ValueId, Option<ValueId>)> = Vec::new();
        for entry in ev.operands(initializer)? {
            let [priority, function, key] = ev.operands(entry)?[..] else {
                return Err(format!(
                    "{} has an entry without three fields",
                    name.escaped()
                ));
            };
            if matches!(ev.constant(function)?, Some(Constant::Null)) {
                break;
            }
            let Some(Constant::Integer(priority)) = ev.constant(priority)? else {
                continue;
            };
            // The unsigned value, at most 65535, the default.
            let value = priority
                .to_u64()
                .filter(|&value| value <= 65535)
                .unwrap_or(65535);
            entries.push((value, function, self.structor_key(key)?));
        }
        entries.sort_by_key(|&(priority, _, _)| priority);
        if self.use_ctors {
            entries.reverse();
        }
        let mut current: Option<ByteString> = None;
        let mut ev = self.evaluator();
        for (priority, function, key) in entries {
            let mut group = None;
            if let Some(key) = key {
                if self.declaration_for_linker(key, declared) {
                    continue;
                }
                group = Some(self.names.symbol(self.ir, format, key));
            }
            let sections = sections
                .ok_or_else(|| format!("{} has no section in this format", name.escaped()))?;
            let section = sections.section(priority, group.as_deref());
            if current.as_ref() != Some(&section) {
                bwrite!(self.out, "{}\n.p2align\t3\n", section);
                current = Some(section);
            }
            let target = ev.evaluate(function)?;
            bwrite!(self.out, "\t.quad\t{}\n", target);
        }
        Ok(())
    }

    fn emit_thread_local(
        &mut self,
        id: GlobalId,
        symbol: &[u8],
        initializer: ValueId,
    ) -> Result<()> {
        let format = self.format;
        let global = self.ir.global(id).map_err(ir_err)?;
        let value_type = self.ir.ty(global.value_type);
        let size = self
            .layout
            .alloc_size(self.ir.types(), value_type)
            .map_err(ir_err)?;
        let alignment = if self.sections.is_none() {
            self.alignment(id)?
        } else {
            self.partitioned_alignment(id)?
        };
        let mut linkage = global.properties().linkage;
        if linkage == Linkage::Common {
            linkage = Linkage::Weak;
        }
        let directives = symbol_directives(
            format,
            symbol,
            linkage,
            global.properties().visibility,
            false,
        );
        let bss = self.thread_local_bss(id, initializer)?;
        let section_bytes = global.properties().section.clone();
        if !format.thread_local_descriptors {
            let section = if self.sections.is_none() {
                self.elf_thread_local_section(id, initializer)?
            } else {
                self.partitioned_data_section(id, initializer, false)?
            };
            self.write_section(&section);
            if alignment > 1 {
                writeln!(self.out, ".p2align\t{}", bit_length_minus_one(alignment)).unwrap();
            }
            self.out.push_bytes(&directives);
            self.out.push_bytes(&fill_name(format.object_type, symbol));
            bwrite!(self.out, "{}:\n", Raw(symbol));
            let evaluator = self.evaluator();
            let mut writer = DataWriter::new(self.out, evaluator);
            writer.constant(initializer, self.ir.types(), value_type)?;
            writer.finish();
            debug_assert_eq!(writer.written, size);
            self.out
                .push_bytes(&fill_size(format.object_size, symbol, size));
            return Ok(());
        }
        if section_bytes.is_some() {
            return Err("Thread-local with a section".into());
        }
        let image = match symbol.strip_suffix(b"\"") {
            Some(stem) => bformat!("{}$tlv$init\"", Raw(stem)),
            None => bformat!("{}$tlv$init", Raw(symbol)),
        };
        if bss {
            bwrite!(
                self.out,
                ".tbss\t{}, {}, {}\n",
                image,
                size,
                bit_length_minus_one(alignment)
            );
        } else {
            self.out
                .push_str(".section\t__DATA,__thread_data,thread_local_regular\n");
            if alignment > 1 {
                writeln!(self.out, ".p2align\t{}", bit_length_minus_one(alignment)).unwrap();
            }
            bwrite!(self.out, "{}:\n", image);
            let evaluator = self.evaluator();
            let mut writer = DataWriter::new(self.out, evaluator);
            writer.constant(initializer, self.ir.types(), value_type)?;
            writer.finish();
        }
        self.out
            .push_str(".section\t__DATA,__thread_vars,thread_local_variables\n.p2align\t3\n");
        self.out.push_bytes(&directives);
        bwrite!(self.out, "{}:\n", Raw(symbol));
        bwrite!(
            self.out,
            "\t.quad\t{}_tlv_bootstrap\n\t.quad\t0\n\t.quad\t{}\n",
            format.global_prefix,
            image
        );
        Ok(())
    }

    fn emit_global(&mut self, id: GlobalId, declared: &HashSet<FunctionId>) -> Result<()> {
        let format = self.format;
        let global = self.ir.global(id).map_err(ir_err)?;
        let name = self.names.name(self.ir, global.value);
        let properties = global.properties();
        let linkage = properties.linkage;
        if name == "llvm.used"
            || name == "llvm.compiler.used"
            || properties.section.as_deref() == Some(b"llvm.metadata")
        {
            return Ok(());
        }
        let initializer = match global.initializer {
            Some(operand) => Some(self.evaluator().operand(operand)?),
            None => None,
        };
        if linkage == Linkage::Appending {
            if name == "llvm.global_ctors" || name == "llvm.global_dtors" {
                if let Some(initializer) = initializer {
                    self.emit_structors(&name, initializer, declared)?;
                }
                return Ok(());
            }
            return Err(format!("Cannot emit appending global {}", name.escaped()));
        }
        let symbol = self.names.symbol(self.ir, format, global.value);
        let Some(initializer) = initializer else {
            let text = self.declaration_directives(&symbol, linkage, properties.visibility);
            self.out.push_bytes(&text);
            return Ok(());
        };
        if linkage == Linkage::AvailableExternally {
            return Ok(());
        }
        if properties.thread_local.is_some() {
            return self.emit_thread_local(id, &symbol, initializer);
        }
        let value_type = self.ir.ty(global.value_type);
        let size = self
            .layout
            .alloc_size(self.ir.types(), value_type)
            .map_err(ir_err)?;
        let alignment = if self.sections.is_none() {
            self.alignment(id)?
        } else {
            self.partitioned_alignment(id)?
        };
        if linkage == Linkage::Common {
            if !format.global_prefix.is_empty() {
                bwrite!(
                    self.out,
                    ".comm\t{},{},{}\n",
                    symbol,
                    size,
                    bit_length_minus_one(alignment)
                );
            } else {
                bwrite!(self.out, ".comm\t{},{},{}\n", symbol, size, alignment);
            }
            return Ok(());
        }
        let section = if self.sections.is_none() {
            self.section(id, initializer)?
        } else {
            self.partitioned_data_section(id, initializer, true)?
        };
        self.write_section(&section);
        if alignment > 1 {
            writeln!(self.out, ".p2align\t{}", bit_length_minus_one(alignment)).unwrap();
        }
        let visibility = self.ir.global(id).map_err(ir_err)?.properties().visibility;
        self.out.push_bytes(&symbol_directives(
            format, &symbol, linkage, visibility, false,
        ));
        self.out.push_bytes(&fill_name(format.object_type, &symbol));
        bwrite!(self.out, "{}:\n", symbol);
        let evaluator = self.evaluator();
        let mut writer = DataWriter::new(self.out, evaluator);
        writer.constant(initializer, self.ir.types(), value_type)?;
        writer.finish();
        if writer.written != size {
            return Err(format!(
                "{}: wrote {} bytes of {size}",
                name.escaped(),
                writer.written
            ));
        }
        self.out
            .push_bytes(&fill_size(format.object_size, &symbol, size));
        Ok(())
    }

    /// The global value under the casts and offsets of an aliasee.
    fn aliased_object(&self, mut value: ValueId) -> Result<ValueId> {
        loop {
            let v = self.ir.value(value).map_err(ir_err)?;
            match (&v.kind, v.constant()) {
                (ValueKind::IndirectSymbol(id), _) => {
                    let target = self.ir.indirect_symbol(*id).map_err(ir_err)?.target;
                    value = self.evaluator().operand(target)?;
                }
                (_, Some(constant)) if !constant.operands().is_empty() => {
                    value = self.evaluator().operand(constant.operands()[0])?;
                }
                _ => return Ok(value),
            }
        }
    }

    fn emit_alias(&mut self, id: crate::llvm_ir::IndirectSymbolId) -> Result<()> {
        let format = self.format;
        let alias = self.ir.indirect_symbol(id).map_err(ir_err)?;
        let name = self.names.name(self.ir, alias.value);
        let symbol = self.names.symbol(self.ir, format, alias.value);
        let aliasee = self.evaluator().operand(alias.target)?;
        let target = self.evaluator().evaluate(aliasee)?;
        if target.minus.is_some() {
            return Err(format!(
                "Cannot emit alias {} of a difference",
                name.escaped()
            ));
        }
        self.out.push_bytes(&symbol_directives(
            format,
            &symbol,
            alias.properties.linkage,
            alias.properties.visibility,
            true,
        ));
        let object = self.aliased_object(aliasee)?;
        if matches!(
            self.ir.value(object).map_err(ir_err)?.kind,
            ValueKind::Function(_)
        ) {
            self.out
                .push_bytes(&fill_name(format.function_type, &symbol));
        }
        if !target.offset.is_zero()
            && let Some(alt_entry) = format.alt_entry
        {
            self.out.push_bytes(&fill_name(alt_entry, &symbol));
        }
        bwrite!(self.out, "{} = {}\n", symbol, target);
        Ok(())
    }

    fn emit_ifunc(&mut self, id: crate::llvm_ir::IndirectSymbolId) -> Result<()> {
        let format = self.format;
        let ifunc = self.ir.indirect_symbol(id).map_err(ir_err)?;
        let name = self.names.name(self.ir, ifunc.value);
        if format.function_type.is_empty() {
            return Err(format!("ifunc {} needs ELF", name.escaped()));
        }
        let symbol = self.names.symbol(self.ir, format, ifunc.value);
        let resolver = self.evaluator().operand(ifunc.target)?;
        if !matches!(
            self.ir.value(resolver).map_err(ir_err)?.kind,
            ValueKind::Function(_)
        ) {
            return Err(format!(
                "ifunc {} needs a function as its resolver",
                name.escaped()
            ));
        }
        let target = self.names.symbol(self.ir, format, resolver);
        self.out.push_bytes(&symbol_directives(
            format,
            &symbol,
            ifunc.properties.linkage,
            ifunc.properties.visibility,
            false,
        ));
        bwrite!(
            self.out,
            ".type\t{},@gnu_indirect_function\n{} = {}\n",
            symbol,
            symbol,
            target
        );
        Ok(())
    }
}

/// Python `x86_emit_globals`: the variables, then aliases and ifuncs, then the directives of
/// the `declarations` (functions only declared here), and with `footer` the format's footer.
/// With `sections`, the ELF section layout places them; `pool_function` is the function whose
/// constant pool they are.
#[allow(clippy::too_many_arguments)] // Python's keywords
pub fn emit_globals(
    out: &mut ByteString,
    ir: &IrModule,
    names: &GlobalNames,
    format: &AssemblyFormat,
    layout: &DataLayout,
    declarations: &[FunctionId],
    footer: bool,
    sections: Option<&mut ElfSections>,
    pool_function: Option<&PoolFunction>,
    use_ctors: bool,
) -> Result<()> {
    let mut emitter = Emitter {
        out,
        ir,
        layout,
        names,
        format,
        unique_sections: HashMap::default(),
        sections,
        pool_function,
        use_ctors,
    };
    let declared: HashSet<FunctionId> = declarations.iter().copied().collect();
    let items: Vec<ModuleItem> = ir.items().to_vec();
    if emitter.sections.is_none() && format.is_elf() {
        emitter.unique_sections = emitter.unique_explicit_sections(&items)?;
    }
    for item in &items {
        if let ModuleItem::Global(id) = item {
            emitter.emit_global(*id, &declared)?;
        }
    }
    // After every definition, as llc does: an alias names one.
    for item in &items {
        if let ModuleItem::IndirectSymbol(id) = item {
            let kind = ir.indirect_symbol(*id).map_err(ir_err)?.kind;
            match kind {
                crate::llvm_ir::IndirectSymbolKind::Alias => emitter.emit_alias(*id)?,
                crate::llvm_ir::IndirectSymbolKind::IFunc => emitter.emit_ifunc(*id)?,
            }
        }
    }
    for &id in declarations {
        let function = ir.function(id).map_err(ir_err)?;
        let name = names.name(ir, function.value);
        if name.starts_with("llvm.") {
            continue;
        }
        let symbol = names.symbol(ir, format, function.value);
        let properties = function.properties();
        let text =
            emitter.declaration_directives(&symbol, properties.linkage, properties.visibility);
        emitter.out.push_bytes(&text);
    }
    if footer {
        if format.is_elf() {
            probe_descriptors(
                emitter.out,
                ir,
                emitter
                    .sections
                    .as_deref()
                    .is_some_and(|s| s.options.functions),
            )?;
            let lines = call_graph_profile(ir, names, format)?;
            emitter.out.push_bytes(&lines);
        }
        emit_module_footer(emitter.out, format, Some(ir));
    }
    Ok(())
}

/// llc's `emitCGProfileMetadata()`: a `.cg_profile caller, callee, count` line per edge of the
/// `CG Profile` module flag, from which the assembler builds `.llvm.call-graph-profile` and the
/// linker orders functions (Python `call_graph_profile`). An endpoint is read through pointer
/// casts; an edge whose endpoint is null (a function deleted after the profile was taken) or has
/// no symbol is left out. Counts are unsigned.
fn call_graph_profile(
    ir: &IrModule,
    names: &GlobalNames,
    format: &AssemblyFormat,
) -> Result<ByteString> {
    let symbol = |value: Option<crate::llvm_ir::ValueId>| -> Result<Option<ByteString>> {
        let Some(value) = value else {
            return Ok(None);
        };
        let function = ir.strip_pointer_casts(value).map_err(ir_err)?;
        let is_function = matches!(
            ir.value(function).map_err(ir_err)?.kind,
            crate::llvm_ir::ValueKind::Function(_)
        );
        if !is_function
            || ir
                .name(function)
                .map_err(ir_err)?
                .is_none_or(<[u8]>::is_empty)
        {
            return Ok(None);
        }
        Ok(Some(names.symbol(ir, format, function)))
    };
    let mut lines = ByteString::new();
    for edge in ir.call_graph_profile().map_err(ir_err)? {
        let caller = symbol(edge.from)?;
        let callee = symbol(edge.to)?;
        let Some(crate::llvm_ir::Constant::Integer(count)) =
            ir.value(edge.count).map_err(ir_err)?.constant()
        else {
            return Err("CG Profile: a count that is not an integer".into());
        };
        let (Some(caller), Some(callee)) = (caller, callee) else {
            continue;
        };
        let bits = match ir.value_type(edge.count).map_err(ir_err)? {
            crate::llvm_ir::Type::Integer(bits) => *bits,
            _ => return Err("CG Profile: a count that is not an integer".into()),
        };
        let modulus = BigInt::from(1) << bits;
        let count = ((count.to_bigint() % &modulus) + &modulus) % &modulus;
        lines.push_str("\t.cg_profile ");
        lines.push_bytes(&caller);
        lines.push_str(", ");
        lines.push_bytes(&callee);
        lines.push_str(&format!(", {count}\n"));
    }
    Ok(lines)
}

/// Name the entries of a function's pool before its code is written: the code refers to them.
pub fn name_constant_pool(
    pool: &str,
    names: &mut SymbolNames,
    format: &AssemblyFormat,
) -> Result<()> {
    let ir = crate::llvm_parse::parse_module(pool).map_err(|e| format!("constant pool: {e:?}"))?;
    names
        .names
        .extend(GlobalNames::new(&ir, format).symbols.names);
    Ok(())
}

/// A function's constant pool, written after the function: `pool` is its text (LLVM global
/// definitions, one per line). The pool's symbols are added to `names`.
pub fn emit_constant_pool(
    out: &mut ByteString,
    pool: &str,
    names: &mut SymbolNames,
    format: &AssemblyFormat,
    layout: &DataLayout,
    sections: Option<&mut ElfSections>,
    pool_function: Option<&PoolFunction>,
) -> Result<()> {
    let ir = crate::llvm_parse::parse_module(pool).map_err(|e| format!("constant pool: {e:?}"))?;
    let pool_names = GlobalNames::new(&ir, format);
    names.names.extend(pool_names.symbols.names.clone());
    emit_globals(
        out,
        &ir,
        &pool_names,
        format,
        layout,
        &[],
        false,
        sections,
        pool_function,
        false,
    )
}

/// Drop the pool entries no final address of the function refers to (Python
/// `prune_constant_pool`).
pub fn prune_constant_pool(context: &crate::mir::Context, function: &mut crate::mir::MIFunction) {
    use crate::mir::OperationProperties;
    use crate::x86::operands::{AddressTarget, PropValue};
    let Some(pool) = function.constant_pool.clone() else {
        return;
    };
    let mut symbols: HashSet<ByteString> = HashSet::default();
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            let Some(properties) = context.properties::<OperationProperties>(operation) else {
                continue;
            };
            for value in properties.fields() {
                let constant = match value {
                    PropValue::Asm(asm) => {
                        for entry in &asm.entries {
                            if let Some(a) = &entry.address
                                && let Some(c) = &a.address
                                && let AddressTarget::Symbol(name) = &c.target
                            {
                                symbols.insert(name.clone());
                            }
                        }
                        continue;
                    }
                    PropValue::Mem(address) => address.address.as_ref(),
                    PropValue::Address(constant) => Some(constant),
                    _ => None,
                };
                if let Some(constant) = constant
                    && let AddressTarget::Symbol(name) = &constant.target
                {
                    symbols.insert(name.clone());
                }
            }
        }
    }
    let kept: Vec<&str> = pool
        .lines()
        .filter(|line| {
            let Some(rest) = line.trim_start().strip_prefix('@') else {
                return true;
            };
            let name = match rest.strip_prefix('"') {
                Some(quoted) => quoted.split('"').next().unwrap_or(""),
                None => rest.split([' ', '=']).next().unwrap_or(""),
            };
            symbols.contains(name.as_bytes())
        })
        .collect();
    function.constant_pool = if kept.is_empty() {
        None
    } else {
        Some(kept.join("\n"))
    };
}

/// With function sections, give each descriptor its own COMDAT group.
fn probe_descriptors(out: &mut ByteString, ir: &IrModule, separate: bool) -> Result<()> {
    use crate::llvm_ir::{MetadataNodeData, MetadataValue};
    let mut section = None;
    for (_, named) in ir.named_metadata_entries() {
        if named.name.as_bytes() != b"llvm.pseudo_probe_desc" {
            continue;
        }
        for &node in named.operands.iter() {
            let Some(MetadataNodeData::Tuple { operands }) =
                &ir.metadata_node(node).map_err(ir_err)?.data
            else {
                return Err("expected a probe descriptor".into());
            };
            let [guid, hash, MetadataValue::String(name)] = &operands[..] else {
                return Err("invalid probe descriptor".into());
            };
            let integer = |field: &MetadataValue| -> Result<i64> {
                let MetadataValue::TypedValue { operand, .. } = field else {
                    return Err("expected a probe descriptor integer".into());
                };
                let Some(Constant::Integer(n)) = ir
                    .value(
                        ir.operand(*operand)
                            .map_err(ir_err)?
                            .value
                            .ok_or("missing operand")?,
                    )
                    .map_err(ir_err)?
                    .constant()
                else {
                    return Err("expected a probe descriptor integer".into());
                };
                n.to_bigint()
                    .to_i64()
                    .ok_or_else(|| "expected an i64 probe descriptor integer".into())
            };
            let guid = integer(guid)?;
            let hash = integer(hash)?;
            let group = if separate {
                // LLVM 23 keeps separate descriptors for different control-flow hashes.
                let symbol = bformat!(
                    ".pseudo_probe_desc_{}.{}",
                    Raw(name),
                    format!("{:x}", hash as u64)
                );
                bformat!("\"G\",@progbits,{},comdat", quoted(&symbol))
            } else {
                ByteString::from("\"\",@progbits")
            };
            if section.as_ref() != Some(&group) {
                bwrite!(out, "\t.section\t.pseudo_probe_desc,{}\n", group);
                section = Some(group);
            }
            out.push_str(&format!("\t.quad\t{guid}\n\t.quad\t{hash}\n"));
            let mut len = name.len();
            if len < 128 {
                out.push_str(&format!("\t.byte\t{len}\n"));
            } else {
                let mut encoded = Vec::new();
                while len >= 128 {
                    encoded.push(len as u8 | 128);
                    len >>= 7;
                }
                encoded.push(len as u8);
                out.push_str(&format!(
                    "\t.ascii\t\"{}\"\n",
                    asm_string(&encoded, ASCII_ESCAPES)
                ));
            }
            if name.len() == 1 {
                out.push_str(&format!("\t.byte\t{}\n", name[0]));
            } else {
                out.push_str(&format!(
                    "\t.ascii\t\"{}\"\n",
                    asm_string(name, ASCII_ESCAPES)
                ));
            }
        }
    }
    Ok(())
}

#[test]
fn probe_descriptor_groups() {
    let ir = crate::llvm_parse::parse_module(
        r#"!llvm.pseudo_probe_desc = !{!0, !1, !2}
!0 = !{i64 1, i64 -2, !"negative"}
!1 = !{i64 2, i64 10, !"small"}
!2 = !{i64 3, i64 11, !"k"}
"#,
    )
    .unwrap();
    let mut out = ByteString::default();
    probe_descriptors(&mut out, &ir, true).unwrap();
    let text = out.to_text();
    assert!(text.contains(
        ".pseudo_probe_desc_negative.fffffffffffffffe,comdat\n\t.quad\t1\n\t.quad\t-2\n"
    ));
    assert!(text.contains(".pseudo_probe_desc_small.a,comdat"));
    assert!(text.ends_with("\t.byte\t1\n\t.byte\t107\n"));
}
