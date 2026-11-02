//! The function attributes LLVM gives an intrinsic by its name, as Python's table has them
//! (`llvm_ir/intrinsics.py`, from LLVM 23). Only an intrinsic declared without attributes of its
//! own takes them. See `scripts/generate_python_intrinsic_attributes.py`.
#[path = "python_intrinsics_table.rs"]
mod table;

/// `(name, argument)` pairs such as `("nounwind", None)` and `("memory", Some("none"))`.
pub type Attributes = &'static [(&'static str, Option<&'static str>)];

/// `Intrinsic::lookupIntrinsicID()`: the table's entry for `name`, which is its own or, for an
/// overloaded intrinsic, one of a prefix that ends before a dot (`llvm.cttz.i32` selects
/// `llvm.cttz`).
pub fn lookup(name: &str) -> Option<Attributes> {
    if !name.starts_with("llvm.") {
        return None;
    }
    let find = |candidate: &str| {
        table::INTRINSICS
            .binary_search_by(|entry| entry.0.cmp(candidate))
            .ok()
            .map(|index| table::INTRINSICS[index])
    };
    let mut candidate = name;
    loop {
        if let Some((found, overloaded, set)) = find(candidate)
            && (found == name || overloaded)
        {
            return Some(table::SETS[usize::from(set)]);
        }
        candidate = candidate.rsplit_once('.')?.0;
    }
}

#[cfg(test)]
mod tests {
    use super::lookup;

    #[test]
    fn overloads_select_their_family_and_unknown_names_nothing() {
        let pdep = lookup("llvm.pdep.i8").unwrap();
        assert!(pdep.contains(&("speculatable", None)) && pdep.contains(&("memory", Some("none"))));
        assert!(lookup("llvm.experimental.cttz.elts.i64.v4i1").is_some());
        assert!(lookup("llvm.no.such.intrinsic").is_none());
        assert!(lookup("printf").is_none());
    }
}
