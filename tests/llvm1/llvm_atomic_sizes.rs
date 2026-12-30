use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    AtomicAccess, AtomicOrdering, InstructionData, IrError, MemoryProperties, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn source(ty: &str, operation: &str) -> String {
    let instruction = match operation {
        "load" => format!("%r = load atomic {ty}, ptr %p monotonic, align 1"),
        "store" => format!("store atomic {ty} %x, ptr %p monotonic, align 1"),
        "rmw" => format!("%r = atomicrmw xchg ptr %p, {ty} %x monotonic"),
        "cmpxchg" => format!("%r = cmpxchg ptr %p, {ty} %x, {ty} %x monotonic monotonic"),
        _ => unreachable!(),
    };
    format!("define void @f(ptr %p, {ty} %x) {{\nentry:\n {instruction}\n ret void\n}}\n")
}

#[test]
fn atomic_instruction_families_enforce_byte_sized_power_of_two_accesses() {
    for bits in [1, 7, 8, 16, 24, 32, 64, 80, 128, 256] {
        for operation in ["load", "store", "rmw", "cmpxchg"] {
            let valid = matches!(bits, 8 | 16 | 32 | 64 | 128 | 256);
            let result = llvm_parse::parse_module(source(&format!("i{bits}"), operation));
            assert_eq!(result.is_ok(), valid, "{bits} {operation}: {result:?}");
            if let Ok(module) = result {
                let output = llvm_print::print_module(&module).unwrap();
                assert_eq!(
                    llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
                    output
                );
            }
        }
    }
    for ty in [
        "half",
        "bfloat",
        "float",
        "double",
        "x86_fp80",
        "fp128",
        "ppc_fp128",
    ] {
        for operation in ["load", "store", "rmw"] {
            let result = llvm_parse::parse_module(source(ty, operation));
            assert_eq!(
                result.is_ok(),
                ty != "x86_fp80",
                "{ty} {operation}: {result:?}"
            );
        }
    }
}

#[test]
fn pointer_access_size_uses_the_value_address_space_and_current_layout() {
    let mut module = Module::new();
    let p0 = TypeRef::PTR;
    let p1 = Type::Pointer { address_space: 1 };
    assert_eq!(module.atomic_access_size_bits(&p0, false), Ok(64));
    module.set_target_data_layout(llvm_parse::parse_data_layout("e-p:64:64-p1:24:32").unwrap());
    assert_eq!(module.atomic_access_size_bits(&p0, false), Ok(64));
    assert_eq!(
        module.atomic_access_size_bits(&p1, false),
        Err(IrError::InvalidAtomic)
    );
    for operation in ["load", "store", "rmw", "cmpxchg"] {
        let input = format!(
            "target datalayout = \"e-p:64:64-p1:24:32\"\n{}",
            source("ptr addrspace(1)", operation)
        );
        assert!(llvm_parse::parse_module(&input).is_err(), "{operation}");
        // The memory address width is independent of the accessed i32 width.
        let input = format!(
            "target datalayout = \"e-p:24:32\"\n{}",
            source("i32", operation)
        );
        llvm_parse::parse_module(&input).unwrap();
    }
    let mut module = llvm_parse::parse_module(source("ptr", "load")).unwrap();
    module.set_target_data_layout(llvm_parse::parse_data_layout("e-p:24:32").unwrap());
    assert_eq!(module.verify(), Err(IrError::InvalidAtomic));
    module.set_target_data_layout(llvm_parse::parse_data_layout("e-p:32:32").unwrap());
    module.verify().unwrap();
}

#[test]
fn elementwise_accesses_check_elements_instead_of_total_vector_width() {
    let mut module = Module::new();
    for (element, valid) in [
        (Type::Integer(32), true),
        (Type::Integer(24), false),
        (Type::X86Fp80, false),
    ] {
        let element = module.intern(element);
        let ty = Type::Vector {
            count: 3,
            scalable: false,
            element,
        };
        assert_eq!(module.atomic_access_size_bits(&ty, true).is_ok(), valid);
        assert_eq!(
            module.atomic_access_size_bits(&ty, false),
            Err(IrError::InvalidAtomic)
        );
    }
    assert_eq!(
        module.atomic_access_size_bits(&Type::Integer(32), true),
        Err(IrError::InvalidAtomic)
    );
    for (ty, valid) in [
        ("<3 x i32>", true),
        ("<3 x i24>", false),
        ("<vscale x 2 x i32>", true),
    ] {
        for operation in ["load", "store", "rmw"] {
            let input = source(ty, operation)
                .replace("atomic ", "atomic elementwise ")
                .replace("atomicrmw ", "atomicrmw elementwise ");
            assert_eq!(
                llvm_parse::parse_module(&input).is_ok(),
                valid,
                "{ty} {operation}"
            );
        }
    }
}

#[test]
fn native_atomic_edits_reject_bad_sizes_without_changing_links_or_properties() {
    let mut module = llvm_parse::parse_module("define void @f(ptr %p, i1 %tiny, i24 %odd, i32 %good) {\nentry:\n %r = load i1, ptr %p\n store i1 %tiny, ptr %p\n store atomic i32 %good, ptr %p monotonic, align 1\n ret void\n}\n").unwrap();
    let (_, function) = module.functions().next().unwrap();
    let odd = function.arguments()[2];
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    let atomic = MemoryProperties {
        atomic: Some(AtomicAccess {
            ordering: AtomicOrdering::Monotonic,
            sync_scope: None,
            elementwise: false,
        }),
        ..MemoryProperties::default()
    };
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_memory_properties(instructions[0], atomic),
        Err(IrError::InvalidAtomic)
    );
    assert_eq!(
        module.set_memory_properties(instructions[1], atomic),
        Err(IrError::InvalidAtomic)
    );
    let pointer_slot = module.instruction(instructions[0]).unwrap().operands()[0];
    let pointer = module.operand(pointer_slot).unwrap().value.unwrap();
    assert_eq!(
        module.rewrite_instruction(
            instructions[0],
            Opcode::Load,
            InstructionData::Memory(atomic),
            &[pointer]
        ),
        Err(IrError::InvalidAtomic)
    );
    let store_slot = module.instruction(instructions[2]).unwrap().operands()[0];
    assert_eq!(
        module.set_operand(store_slot, odd),
        Err(IrError::InvalidAtomic)
    );
    assert!(module.uses(odd).unwrap().is_empty());
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.verify().unwrap();
}

#[cfg(debug_assertions)]
#[test]
fn atomic_size_queries_bind_aliases_and_reject_foreign_or_non_scalar_types() {
    let mut module = Module::new();
    module
        .add_type_definition("I", Some(Type::Integer(32)))
        .unwrap();
    assert_eq!(
        module.atomic_access_size_bits(&Type::Named("I".into()), false),
        Ok(32)
    );
    let mut other = Module::new();
    let foreign = other.declare_struct("Foreign").unwrap();
    assert_eq!(
        module.atomic_access_size_bits(&Type::Identified(foreign), false),
        Err(IrError::ForeignHandle)
    );
    for ty in [
        Type::Void,
        Type::Token,
        Type::Struct {
            fields: vec![TypeRef::I32],
            packed: false,
        },
        Type::Array {
            count: 2,
            element: TypeRef::I32,
        },
    ] {
        assert_eq!(
            module.atomic_access_size_bits(&ty, false),
            Err(IrError::InvalidAtomic)
        );
    }
}

#[test]
fn default_atomic_alignment_uses_the_whole_store_size() {
    let source = r#"define void @f(ptr %p, ptr %q, <2 x float> %v) {
        %a = cmpxchg ptr %p, ptr %q, ptr null seq_cst monotonic, !note !0
        %b = atomicrmw add ptr %p, i32 1 seq_cst
        %c = atomicrmw elementwise fadd ptr %p, <2 x float> %v seq_cst
        %d = atomicrmw xchg ptr %p, i32 2 seq_cst, align 8
        ret void
    }
    !0 = !{}"#;
    let module = llvm_parse::parse_module(source).unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    for expected in [
        "ptr null seq_cst monotonic, align 8, !note",
        "i32 1 seq_cst, align 4",
        "<2 x float> %v seq_cst, align 8",
        "i32 2 seq_cst, align 8",
    ] {
        assert!(text.contains(expected), "{text}");
    }
}
