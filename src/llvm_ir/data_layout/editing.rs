//! Validated target-property edits. Type-context snapshots are independent.
use super::*;

fn bounded(value: u64, allow_zero: bool) -> Result<(), LayoutError> {
    if value >= 1 << 24 || !allow_zero && value == 0 {
        return Err(invalid("number out of range"));
    }
    Ok(())
}
fn regular_alignment(value: Alignment) -> Result<(), LayoutError> {
    for alignment in [value.abi, value.preferred] {
        if !alignment.is_power_of_two()
            || alignment.checked_mul(8).is_none_or(|bits| bits >= 1 << 24)
        {
            return Err(invalid("alignment must be a bounded power of two in bytes"));
        }
    }
    if value.preferred < value.abi {
        return Err(invalid("preferred alignment is less than ABI alignment"));
    }
    Ok(())
}
fn optional_alignment(value: Option<u64>) -> Result<(), LayoutError> {
    if value.is_some_and(|alignment| !alignment.is_power_of_two() || alignment > (1 << 60)) {
        return Err(invalid(
            "alignment must be a power of two representable as u64 bits",
        ));
    }
    Ok(())
}

impl DataLayout {
    /// Restore LLVM's default entry, or remove an override with no default.
    pub fn reset_integer_alignment(&mut self, width: u64) -> Result<bool, LayoutError> {
        bounded(width, false)?;
        Ok(reset_entry(
            &mut self.integers,
            &Self::default_ref().integers,
            width,
        ))
    }
    pub fn reset_float_alignment(&mut self, width: u64) -> Result<bool, LayoutError> {
        bounded(width, false)?;
        Ok(reset_entry(
            &mut self.floats,
            &Self::default_ref().floats,
            width,
        ))
    }
    pub fn reset_vector_alignment(&mut self, width: u64) -> Result<bool, LayoutError> {
        bounded(width, false)?;
        Ok(reset_entry(
            &mut self.vectors,
            &Self::default_ref().vectors,
            width,
        ))
    }
    /// Restore the default pointer layout for space zero, or remove another
    /// space's explicit entry so that it inherits space zero again.
    pub fn reset_pointer_layout(&mut self, space: u32) -> Result<bool, LayoutError> {
        bounded(u64::from(space), true)?;
        Ok(reset_entry(
            &mut self.pointers,
            &Self::default_ref().pointers,
            space,
        ))
    }

    pub fn little_endian(&self) -> bool {
        self.little_endian
    }
    pub fn stack_alignment(&self) -> Option<u64> {
        self.stack_alignment
    }
    pub fn program_address_space(&self) -> u32 {
        self.program_address_space
    }
    pub fn globals_address_space(&self) -> u32 {
        self.globals_address_space
    }
    pub fn alloca_address_space(&self) -> u32 {
        self.alloca_address_space
    }
    pub fn vectors_element_aligned(&self) -> bool {
        self.vectors_element_aligned
    }
    pub fn aggregate_alignment(&self) -> Alignment {
        self.aggregate_alignment
    }
    pub fn integer_alignments(&self) -> impl DoubleEndedIterator<Item = (u64, Alignment)> + '_ {
        self.integers.iter().map(|(&bits, &align)| (bits, align))
    }
    pub fn float_alignments(&self) -> impl DoubleEndedIterator<Item = (u64, Alignment)> + '_ {
        self.floats.iter().map(|(&bits, &align)| (bits, align))
    }
    pub fn vector_alignments(&self) -> impl DoubleEndedIterator<Item = (u64, Alignment)> + '_ {
        self.vectors.iter().map(|(&bits, &align)| (bits, align))
    }
    pub fn pointer_layouts(&self) -> impl DoubleEndedIterator<Item = (u32, PointerLayout)> + '_ {
        self.pointers
            .iter()
            .map(|(&space, &layout)| (space, layout))
    }

    pub fn set_little_endian(&mut self, value: bool) {
        self.little_endian = value;
    }
    pub fn set_vectors_element_aligned(&mut self, value: bool) {
        self.vectors_element_aligned = value;
    }
    /// Natural stack alignment in bytes; None clears the target requirement.
    pub fn set_stack_alignment(&mut self, value: Option<u64>) -> Result<(), LayoutError> {
        optional_alignment(value)?;
        self.stack_alignment = value;
        Ok(())
    }
    pub fn set_program_address_space(&mut self, value: u32) -> Result<(), LayoutError> {
        bounded(u64::from(value), true)?;
        self.program_address_space = value;
        Ok(())
    }
    pub fn set_globals_address_space(&mut self, value: u32) -> Result<(), LayoutError> {
        bounded(u64::from(value), true)?;
        self.globals_address_space = value;
        Ok(())
    }
    pub fn set_alloca_address_space(&mut self, value: u32) -> Result<(), LayoutError> {
        bounded(u64::from(value), true)?;
        self.alloca_address_space = value;
        Ok(())
    }
    pub fn set_mangling_mode(&mut self, value: Option<ManglingMode>) {
        self.mangling_mode = value;
    }
    /// Function-pointer alignment is in bytes. The kind is retained even for None.
    pub fn set_function_pointer_alignment(
        &mut self,
        value: FunctionPointerAlignment,
    ) -> Result<(), LayoutError> {
        optional_alignment(value.alignment)?;
        self.function_pointer_alignment = value;
        Ok(())
    }
    pub fn set_aggregate_alignment(&mut self, value: Alignment) -> Result<(), LayoutError> {
        regular_alignment(value)?;
        self.aggregate_alignment = value;
        Ok(())
    }
    pub fn set_integer_alignment(
        &mut self,
        width: u64,
        value: Alignment,
    ) -> Result<(), LayoutError> {
        bounded(width, false)?;
        regular_alignment(value)?;
        if width == 8 && value.abi != 1 {
            return Err(invalid("i8 must have byte alignment"));
        }
        self.integers.insert(width, value);
        Ok(())
    }
    pub fn set_float_alignment(&mut self, width: u64, value: Alignment) -> Result<(), LayoutError> {
        bounded(width, false)?;
        regular_alignment(value)?;
        self.floats.insert(width, value);
        Ok(())
    }
    pub fn set_vector_alignment(
        &mut self,
        width: u64,
        value: Alignment,
    ) -> Result<(), LayoutError> {
        bounded(width, false)?;
        regular_alignment(value)?;
        self.vectors.insert(width, value);
        Ok(())
    }
    pub fn set_pointer_layout(
        &mut self,
        space: u32,
        value: PointerLayout,
    ) -> Result<(), LayoutError> {
        bounded(u64::from(space), true)?;
        bounded(value.bits, false)?;
        bounded(value.index_bits, false)?;
        regular_alignment(value.alignment)?;
        if value.index_bits > value.bits {
            return Err(invalid("pointer index width exceeds size"));
        }
        self.pointers.insert(space, value);
        Ok(())
    }
    /// Replace the ordered list; duplicates are retained and zero is invalid.
    pub fn set_native_integer_widths(&mut self, values: &[u32]) -> Result<(), LayoutError> {
        if values.contains(&0) {
            return Err(invalid("native widths must be nonzero"));
        }
        self.native_integer_widths = values.to_vec();
        Ok(())
    }
    /// Replace the ordered list; zero cannot be a non-integral address space.
    pub fn set_non_integral_address_spaces(&mut self, values: &[u32]) -> Result<(), LayoutError> {
        if values.contains(&0) {
            return Err(invalid("address space zero cannot be non-integral"));
        }
        self.non_integral_address_spaces = values.to_vec();
        Ok(())
    }
}

fn reset_entry<K: Ord + Copy, V: Copy + PartialEq>(
    entries: &mut BTreeMap<K, V>,
    defaults: &BTreeMap<K, V>,
    key: K,
) -> bool {
    if let Some(&value) = defaults.get(&key) {
        entries.insert(key, value) != Some(value)
    } else {
        entries.remove(&key).is_some()
    }
}
