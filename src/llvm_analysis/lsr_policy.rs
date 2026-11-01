//! Target hooks needed by LSR, including the reference x86 small/PIC policy.
use super::lsr_uses::UseKind;
use crate::llvm_ir::{IrError, Module, Type, ValueId};
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AddressMode {
    pub base_global: Option<ValueId>,
    pub offset: i64,
    pub has_base_reg: bool,
    pub scale: i64,
}
/// Provisional reference weights. TODO: tune costs once the x86 backend is modeled.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Cost {
    pub insns: i64,
    pub num_regs: i64,
    pub addrec_cost: i64,
    pub num_iv_muls: i64,
    pub num_base_adds: i64,
    pub imm_cost: i64,
    pub setup_cost: i64,
    pub scale_cost: i64,
}
pub trait StrengthReductionPolicy {
    /// Whether replacing int-to-float reads with a scalar floating counter is
    /// legal for this target. Detailed profitability remains backend work.
    fn legal_shadow_float_type(&self, _ty: &Type) -> bool {
        false
    }

    fn legal_addressing_mode(
        &self,
        module: &Module,
        access: Option<&Type>,
        mode: AddressMode,
    ) -> Result<bool, IrError>;
    fn scaling_factor_cost(
        &self,
        module: &Module,
        access: Option<&Type>,
        mode: AddressMode,
    ) -> Result<Option<u32>, IrError>;
    fn legal_add_immediate(&self, value: i64) -> bool;
    fn legal_icmp_immediate(&self, value: i64) -> bool;
    fn truncate_free(&self, from: u32, to: u32) -> bool;
    fn number_of_registers(&self) -> u32;
    fn can_macro_fuse_compare(&self) -> bool;
    fn immediate_setup_cost(&self, value: i64, bits: u32) -> u32;
    fn cost_less(&self, a: Cost, b: Cost) -> bool;
}
/// The generic x86-64 target tunes for compare and branch fusion.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct X86StrengthReductionPolicy {
    pub extended_gprs: bool,
    pub macro_fusion: bool,
    pub branch_fusion: bool,
}
impl Default for X86StrengthReductionPolicy {
    fn default() -> Self {
        Self {
            extended_gprs: false,
            macro_fusion: true,
            branch_fusion: false,
        }
    }
}
impl StrengthReductionPolicy for X86StrengthReductionPolicy {
    fn legal_shadow_float_type(&self, ty: &Type) -> bool {
        matches!(ty, Type::Float | Type::Double | Type::X86Fp80)
    }

    fn legal_addressing_mode(
        &self,
        module: &Module,
        _access: Option<&Type>,
        mode: AddressMode,
    ) -> Result<bool, IrError> {
        let local = mode
            .base_global
            .map(|global| module.global_value_is_dso_local(global))
            .transpose()?;
        if i32::try_from(mode.offset).is_err() {
            return Ok(false);
        }
        if let Some(local) = local
            && (mode.offset >= 16 * 1024 * 1024 || !local || mode.offset != 0 || mode.scale > 1)
        {
            return Ok(false);
        }
        Ok(matches!(mode.scale, 0 | 1 | 2 | 4 | 8)
            || !mode.has_base_reg && matches!(mode.scale, 3 | 5 | 9))
    }
    fn scaling_factor_cost(
        &self,
        module: &Module,
        access: Option<&Type>,
        mode: AddressMode,
    ) -> Result<Option<u32>, IrError> {
        Ok(self
            .legal_addressing_mode(module, access, mode)?
            .then_some(u32::from(mode.scale != 0)))
    }
    fn legal_add_immediate(&self, value: i64) -> bool {
        i32::try_from(value).is_ok()
    }
    fn legal_icmp_immediate(&self, value: i64) -> bool {
        i32::try_from(value).is_ok()
    }
    fn truncate_free(&self, from: u32, to: u32) -> bool {
        from > to
    }
    fn number_of_registers(&self) -> u32 {
        if self.extended_gprs { 32 } else { 16 }
    }
    fn can_macro_fuse_compare(&self) -> bool {
        self.macro_fusion || self.branch_fusion
    }
    fn immediate_setup_cost(&self, value: i64, _bits: u32) -> u32 {
        u32::from(value != 0)
    }
    fn cost_less(&self, a: Cost, b: Cost) -> bool {
        let key = |c: Cost| {
            [
                c.insns,
                c.num_regs,
                c.addrec_cost,
                c.num_iv_muls,
                c.num_base_adds,
                c.scale_cost,
                c.imm_cost,
                c.setup_cost,
            ]
        };
        key(a) < key(b)
    }
}
pub fn am_completely_folded(
    policy: &impl StrengthReductionPolicy,
    module: &Module,
    kind: UseKind,
    access: Option<&Type>,
    mode: AddressMode,
) -> Result<bool, IrError> {
    if let Some(global) = mode.base_global {
        module.global_value_is_dso_local(global)?;
    }
    Ok(match kind {
        UseKind::Address => return policy.legal_addressing_mode(module, access, mode),
        UseKind::IcmpZero => {
            mode.base_global.is_none()
                && !(mode.scale != 0 && mode.has_base_reg && mode.offset != 0)
                && matches!(mode.scale, 0 | -1)
                && (mode.offset == 0
                    || policy.legal_icmp_immediate(if mode.scale == 0 {
                        mode.offset.wrapping_neg()
                    } else {
                        mode.offset
                    }))
        }
        UseKind::Basic => mode.base_global.is_none() && mode.scale == 0 && mode.offset == 0,
        UseKind::Special => {
            mode.base_global.is_none() && matches!(mode.scale, 0 | -1) && mode.offset == 0
        }
    })
}
pub fn am_completely_folded_range(
    policy: &impl StrengthReductionPolicy,
    module: &Module,
    offsets: std::ops::RangeInclusive<i64>,
    kind: UseKind,
    access: Option<&Type>,
    mode: AddressMode,
) -> Result<bool, IrError> {
    if let Some(global) = mode.base_global {
        module.global_value_is_dso_local(global)?;
    }
    let (min, max) = (*offsets.start(), *offsets.end());
    let (Some(low), Some(high)) = (mode.offset.checked_add(min), mode.offset.checked_add(max))
    else {
        return Ok(false);
    };
    if min > max {
        return Ok(false);
    }
    Ok(am_completely_folded(
        policy,
        module,
        kind,
        access,
        AddressMode {
            offset: low,
            ..mode
        },
    )? && am_completely_folded(
        policy,
        module,
        kind,
        access,
        AddressMode {
            offset: high,
            ..mode
        },
    )?)
}
pub fn always_foldable(
    policy: &impl StrengthReductionPolicy,
    module: &Module,
    kind: UseKind,
    access: Option<&Type>,
    global: Option<ValueId>,
    offset: i64,
    mut has_base_reg: bool,
) -> Result<bool, IrError> {
    if let Some(global) = global {
        module.global_value_is_dso_local(global)?;
    }
    if offset == 0 && global.is_none() {
        return Ok(true);
    }
    let mut scale = if kind == UseKind::IcmpZero { -1 } else { 1 };
    if !has_base_reg && scale == 1 {
        scale = 0;
        has_base_reg = true;
    }
    am_completely_folded(
        policy,
        module,
        kind,
        access,
        AddressMode {
            base_global: global,
            offset,
            has_base_reg,
            scale,
        },
    )
}
