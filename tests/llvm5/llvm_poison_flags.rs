use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn native_integer_promises_can_be_dropped_without_rebuilding_values_or_uses() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let x = module.add_argument(f, Type::Integer(32), None).unwrap();
    let block = module.append_block(f, None).unwrap();
    let mut current = x;
    let mut operations = vec![];
    for opcode in [
        Opcode::Add,
        Opcode::Sub,
        Opcode::Mul,
        Opcode::Shl,
        Opcode::UDiv,
        Opcode::SDiv,
        Opcode::LShr,
        Opcode::AShr,
        Opcode::Or,
    ] {
        let flags = match opcode {
            Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl => IntegerFlags {
                nuw: true,
                nsw: true,
                ..Default::default()
            },
            Opcode::Or => IntegerFlags {
                disjoint: true,
                ..Default::default()
            },
            _ => IntegerFlags {
                exact: true,
                ..Default::default()
            },
        };
        let id = module
            .append_instruction_with_operands(
                block,
                opcode,
                Some((TypeRef::I32, None)),
                InstructionData::IntegerArithmetic(flags),
                &[current, x],
            )
            .unwrap();
        current = module.instruction(id).unwrap().result.unwrap();
        operations.push(id);
    }
    module
        .append_instruction_with_operands(
            block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[current],
        )
        .unwrap();
    let before_uses = module.value(x).unwrap().uses().to_vec();
    for id in operations {
        let original = module.instruction(id).unwrap();
        assert!(original.has_poison_generating_flags());
        let result = original.result;
        let slots = original.operands().to_vec();
        assert_eq!(module.drop_poison_generating_flags(id), Ok(true));
        let edited = module.instruction(id).unwrap();
        assert_eq!(edited.result, result);
        assert_eq!(edited.operands(), slots);
        assert_eq!(edited.integer_flags(), Some(IntegerFlags::default()));
        assert!(!edited.has_poison_generating_flags());
    }
    assert_eq!(module.value(x).unwrap().uses(), before_uses);
    stable(&module);
}

const SOURCE: &str = r#"
declare float @callee(float) nounwind
define float @f(i32 %i, i64 %wide, ptr %p, float %x, float %y, i1 %c) {
entry:
  %a = trunc nuw nsw i64 %wide to i32
  %b = zext nneg i32 %i to i64
  %d = uitofp nneg nnan ninf nsz i32 %i to float
  %e = addrspacecast nonnull ptr %p to ptr addrspace(1)
  %cmp = icmp samesign slt i32 %a, %i
  %g = getelementptr inbounds nuw i32, ptr %p, i32 %i
  %h = getelementptr nusw i32, ptr %p, i32 %i
  %j = getelementptr nuw i32, ptr %p, i32 %i
  %neg = fneg fast float %x
  %sum = fadd fast float %neg, %y, !annotation !0
  %less = fcmp fast olt float %sum, %y
  %sel = select fast i1 %c, float %sum, float %x
  %ext = fpext nnan ninf arcp float %sel to double
  %narrow = fptrunc nnan ninf contract double %ext to float
  %call = call fast float @callee(float %narrow)
  br i1 %c, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %phi = phi fast float [ %call, %left ], [ %y, %right ]
  ret float %phi
}
!0 = !{!"keep"}
"#;

#[test]
fn modern_cast_gep_comparison_and_all_fast_math_payloads_keep_unrelated_properties() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids: Vec<_> = module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .collect();
    let mut changed = 0;
    for id in ids {
        let original = module.instruction(id).unwrap();
        let expected = original.has_poison_generating_flags();
        let result = original.result;
        let operands = original.operands().to_vec();
        let metadata = original.metadata().to_vec();
        let fast_math = original.fast_math_flags();
        let did_change = module.drop_poison_generating_flags(id).unwrap();
        assert_eq!(did_change, expected);
        changed += usize::from(did_change);
        let edited = module.instruction(id).unwrap();
        assert!(!edited.has_poison_generating_flags());
        assert_eq!(edited.result, result);
        assert_eq!(edited.operands(), operands);
        assert_eq!(edited.metadata(), metadata);
        if let Some(mut flags) = fast_math {
            flags.nnan = false;
            flags.ninf = false;
            assert_eq!(edited.fast_math_flags(), Some(flags));
        }
        let before = format!("{module:?}");
        assert_eq!(module.drop_poison_generating_flags(id), Ok(false));
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(changed, 16);
    let text = stable(&module);
    assert!(text.contains("getelementptr i32"));
    assert!(text.contains("icmp slt"));
    assert!(text.contains("fadd reassoc nsz arcp contract afn"));
    assert!(text.contains("!annotation"));
    assert!(text.contains("nounwind"));
}

#[cfg(debug_assertions)]
#[test]
fn flag_free_noops_keep_hints_and_foreign_or_erased_handles_leave_state_unchanged() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\n %a = add i32 %x, %x\n ret i32 %a\n uselistorder i32 %x, { 1, 0 }\n}\n").unwrap();
    let f = module.functions().next().unwrap().0;
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let id = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let mut foreign = llvm_parse::parse_module(SOURCE).unwrap();
    let foreign_id = foreign
        .block(
            foreign
                .functions()
                .find(|(_, f)| !f.blocks().is_empty())
                .unwrap()
                .1
                .blocks()
                .first()
                .copied()
                .unwrap(),
        )
        .unwrap()
        .instructions()[3];
    let before = format!("{module:?}");
    assert_eq!(module.drop_poison_generating_flags(id), Ok(false));
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module.drop_poison_generating_flags(foreign_id),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    foreign.erase_instruction(foreign_id).unwrap();
    let before = format!("{foreign:?}");
    assert_eq!(
        foreign.drop_poison_generating_flags(foreign_id),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{foreign:?}"), before);
    stable(&module);
}
