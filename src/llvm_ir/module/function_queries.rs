//! Function properties resolved through shared attributes and target layout.
use super::*;
use crate::llvm_ir::{DataLayout, FunctionPointerAlignmentKind};

impl Module {
    /// Effective function alignment in bytes, or None when unspecified.
    /// Legacy alignment attributes override the separate property. The last
    /// inline entry wins, followed by referenced groups in reference order,
    /// matching LLVM's attribute-builder merge. Unresolved groups are errors.
    /// This query preserves shared group identity and does not normalize storage.
    pub fn function_alignment(&self, function: FunctionId) -> Result<Option<u64>, IrError> {
        let alignment = self.function(function)?.properties.alignment;
        Ok(self
            .function_attributes(function)?
            .into_iter()
            .rev()
            .find_map(|attribute| match attribute {
                Attribute::Integer {
                    kind: AttributeKind::Alignment,
                    value,
                } => Some(*value),
                _ => None,
            })
            .or(alignment))
    }

    /// Known alignment of a function pointer in bytes under the module layout.
    /// This is separate from the alignment of the function and pointer storage.
    /// An absent layout uses the ordinary default layout, not target inference.
    pub fn function_pointer_alignment(&self, function: FunctionId) -> Result<u64, IrError> {
        self.function_pointer_alignment_with_layout(function, self.data_layout())
    }

    /// Like function_pointer_alignment using an explicit analysis layout.
    /// Independent (Fi) rules use only the target minimum, defaulting to one.
    /// MultipleOfFunctionAlignment (Fn) rules take the maximum of that minimum
    /// and the effective function alignment. Thus Fi0 and Fn0 differ even though
    /// neither specifies a minimum. Unresolved attribute groups are errors.
    pub fn function_pointer_alignment_with_layout(
        &self,
        function: FunctionId,
        layout: &DataLayout,
    ) -> Result<u64, IrError> {
        let alignment = self.function_alignment(function)?.unwrap_or(1);
        let rule = layout.function_pointer_alignment();
        let minimum = rule.alignment.unwrap_or(1);
        Ok(match rule.kind {
            FunctionPointerAlignmentKind::Independent => minimum,
            FunctionPointerAlignmentKind::MultipleOfFunctionAlignment => minimum.max(alignment),
        })
    }
}
