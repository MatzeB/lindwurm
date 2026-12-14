//! Branch probabilities of `python/test/inputs/branch_probability.ll` against what
//! `opt -passes='print<branch-prob>'` (LLVM 23.1) prints, as Python's `test_matches_llvm`.

use llparse::llvm_analysis::branch_probability::llvm_branch_probabilities;
use llparse::llvm_parse;
use std::collections::BTreeSet;
use std::path::Path;

/// Per block with several successors, per successor in order, the sum over the slots that go
/// there.
const LLVM_EDGES: &[(&str, &str, &[u64])] = &[
    ("pointers", "entry", &[0x30000000, 0x50000000]),
    ("pointers", "b", &[0x50000000, 0x30000000]),
    ("zero", "entry", &[0x80000000, 0x80000000]),
    ("zero", "b1", &[0x50000000, 0x30000000]),
    ("zero", "b2", &[0x30000000, 0x50000000]),
    ("zero", "b3", &[0x50000000, 0x30000000]),
    ("zero", "b4", &[0x30000000, 0x50000000]),
    ("zero", "b5", &[0x30000000, 0x50000000]),
    ("zero", "b6", &[0x50000000, 0x30000000]),
    ("zero", "b7", &[0x40000000, 0x40000000]),
    ("zero", "b8", &[0x40000000, 0x40000000]),
    ("zero_bool", "entry", &[0x40000000, 0x40000000]),
    ("zero_bool", "b1", &[0x30000000, 0x50000000]),
    ("zero_bool", "b2", &[0x30000000, 0x50000000]),
    ("strings", "entry", &[0x30000000, 0x50000000]),
    ("floats", "entry", &[0x50000000, 0x30000000]),
    ("floats", "b1", &[0x30000000, 0x50000000]),
    ("floats", "b2", &[0x50000000, 0x30000000]),
    ("floats", "b3", &[0x7FFFF800, 0x00000800]),
    ("floats", "b4", &[0x00000800, 0x7FFFF800]),
    ("floats", "b5", &[0x40000000, 0x40000000]),
    ("loops", "header", &[0x04000000, 0x7C000000]),
    ("loops", "latch", &[0x7C000000, 0x04000000]),
    ("dead_ends", "entry", &[0x00000000, 0x80000000]),
    ("dead_ends", "b1", &[0x00000800, 0x7FFFF800]),
    ("dead_ends", "b2", &[0x078780E3, 0x78787F1D]),
    ("dead_ends", "b3", &[0x00000800, 0x7FFFF800]),
    ("dead_loop", "entry", &[0x00000800, 0x7FFFF800]),
    ("dead_loop", "loop", &[0x7FFFF800, 0x00000800]),
    ("weights", "entry", &[0x7FEF9FCB, 0x00106035]),
    ("weights", "b1", &[0x00106035, 0x7FEF9FCB]),
    ("weights", "b2", &[0x00000001, 0x7FFFFFFF]),
    ("weights", "b3", &[0x0CCCCCCD, 0x26666666, 0x4CCCCCCD]),
    (
        "switches",
        "entry",
        &[0x00000000, 0x2AAAAAAB, 0x55555556, 0x55555556],
    ),
    ("invokes", "entry", &[0x7FFFF800, 0x00000800]),
    ("counter", "loop", &[0x2AAAA8E4, 0x5555571C]),
    ("counter", "wrap", &[0x7C000000, 0x04000000]),
    ("library_calls", "entry", &[0x40000000, 0x40000000]),
    ("library_calls", "b2", &[0x30000000, 0x50000000]),
    ("library_calls", "b4", &[0x50000000, 0x30000000]),
    ("library_calls", "b6", &[0x30000000, 0x50000000]),
    ("library_calls", "b8", &[0x30000000, 0x50000000]),
    ("noreturn_call_type", "entry", &[0x00000800, 0x7FFFF800]),
];

#[test]
fn branch_probabilities_match_llvm() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/inputs/branch_probability.ll");
    let source = std::fs::read_to_string(&path).unwrap();
    let module = llvm_parse::parse_module(&source).unwrap();
    let mut seen = BTreeSet::new();
    for (function, data) in module.functions() {
        if data.blocks().is_empty() {
            continue;
        }
        let name = module.name_str(data.value).unwrap().unwrap().to_string();
        for (block, slots) in llvm_branch_probabilities(&module, function, None).unwrap() {
            let successors = module.successors(block).unwrap();
            let edges: Vec<u64> = successors
                .iter()
                .map(|s| {
                    successors
                        .iter()
                        .zip(&slots)
                        .filter(|(other, _)| *other == s)
                        .map(|(_, share)| share)
                        .sum()
                })
                .collect();
            let label = module
                .name_str(module.block(block).unwrap().value)
                .unwrap()
                .unwrap()
                .to_string();
            let expected = LLVM_EDGES
                .iter()
                .find(|(f, b, _)| *f == name && *b == label)
                .unwrap_or_else(|| panic!("{name} {label} not in the table"));
            assert_eq!(edges, expected.2, "{name} {label}");
            seen.insert((name.clone(), label));
        }
    }
    let all: BTreeSet<_> = LLVM_EDGES
        .iter()
        .map(|(f, b, _)| (f.to_string(), b.to_string()))
        .collect();
    assert_eq!(seen, all);
}
