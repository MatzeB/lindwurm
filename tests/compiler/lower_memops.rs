//! `split_at_stores()` (Python `test/unit/test_isel_memops.py`).

use llparse::isel::lower_memops::{
    MemOpAccess, MemoryLoweringPolicy, plan_memory_accesses, scalar_accesses, split_at_stores,
};
use llparse::mir::LlvmType;

fn vector_policy() -> MemoryLoweringPolicy {
    let mut accesses = vec![MemOpAccess {
        ty: LlvmType::Vector {
            scalable: false,
            count: 16,
            element: Box::new(LlvmType::Integer(8)),
        },
        minimum_alignment: 1,
    }];
    accesses.extend(scalar_accesses());
    MemoryLoweringPolicy {
        max_bytes: 512,
        accesses,
        max_copy_stores: 8,
        max_set_stores: 16,
        allow_overlap: true,
        disambiguation: None,
    }
}

/// A copy's size, the ranges stored before it and the expected reads (offset, size).
type Case = (u64, &'static [(u64, u64)], &'static [(u64, u64)]);

#[test]
fn split_at_stores_ends_reads_at_store_edges() {
    let policy = vector_policy();
    let cases: [Case; 6] = [
        // Two words stored, one 16-byte read: a read per word.
        (16, &[(0, 8), (8, 16)], &[(0, 8), (8, 8)]),
        // One word: the read ends at its edge; the rest stays one read.
        (16, &[(0, 8)], &[(0, 8), (8, 8)]),
        // One store covers the read: unchanged.
        (16, &[(0, 16)], &[(0, 16)]),
        // The second word of a vector read, then a word that no store wrote.
        (24, &[(8, 16)], &[(0, 8), (8, 8), (16, 8)]),
        // A dword inside the first of two vectors.
        (32, &[(4, 8)], &[(0, 4), (4, 4), (8, 8), (16, 16)]),
        // Nothing stored.
        (32, &[], &[(0, 16), (16, 16)]),
    ];
    for (size, stored, expected) in cases {
        let chunks = plan_memory_accesses(size, 8, 8, &policy, size).expect("a plan");
        let split = split_at_stores(chunks, stored, 8, 8, &policy);
        let got: Vec<(u64, u64)> = split.iter().map(|(o, a)| (*o, a.size())).collect();
        assert_eq!(got, expected, "size {size}, stored {stored:?}");
        let mut covered: Vec<u64> = split.iter().flat_map(|(o, a)| *o..*o + a.size()).collect();
        covered.sort_unstable();
        assert_eq!(covered, (0..size).collect::<Vec<_>>());
    }
}
