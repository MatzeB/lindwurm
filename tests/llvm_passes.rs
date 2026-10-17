use llparse::llvm_ir::DataLayout;
use llparse::llvm_passes::syntax::{
    AffineRecurrence, StrengthReduceError, form_simple_lcssa, prepare_scalar_geps_with_layout,
    replace_all_local_uses, simple_affine_recurrences, split_self_loop_preheader,
    x86_strength_reduce, x86_strength_reduce_with_layout,
};
use llparse::{llvm_parse, llvm_print};

#[test]
fn loop_free_first_stage_matches_python_no_change() {
    let source = "define i32 @choose(i1 %c, i32 %x) {\nentry:\n  br i1 %c, label %yes, label %no\nyes:\n  br label %exit\nno:\n  br label %exit\nexit:\n  %r = phi i32 [%x, %yes], [0, %no]\n  ret i32 %r\n}\n";
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let before = llvm_print::syntax::print_module(&module);
    assert_eq!(
        x86_strength_reduce(
            module
                .items
                .iter_mut()
                .find_map(|item| match item {
                    llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
                    _ => None,
                })
                .unwrap()
        ),
        Ok(false)
    );
    assert_eq!(llvm_print::syntax::print_module(&module), before);
}

#[test]
fn reachable_loop_is_reported_instead_of_silently_skipped() {
    let source = "define void @f() {\nentry:\n  br label %loop\nloop:\n  br label %loop\n}\n";
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(
        x86_strength_reduce(function),
        Err(StrengthReduceError::LoopUnsupported("f".into()))
    );
}

#[test]
fn unreachable_cycle_does_not_block_first_stage() {
    let source = "define void @f() {\nentry:\n  ret void\ndead:\n  br label %dead\n}\n";
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(false));
}

#[test]
fn simple_count_up_loop_becomes_countdown() {
    let source = include_str!("fixtures/strength_reduce_countdown.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if !function.declaration => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(true));
    assert_eq!(x86_strength_reduce(function), Ok(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%lsr.iv = phi i64 [%lsr.iv.next, %loop], [%n, %entry]"));
    assert!(printed.contains("%lsr.iv.next = add i64 %lsr.iv, -1"));
    assert!(!printed.contains("%d = sub"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn two_block_count_up_loop_becomes_countdown() {
    let source = include_str!("fixtures/strength_reduce_two_block_countdown.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(true));
    assert_eq!(x86_strength_reduce(function), Ok(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%lsr.iv = phi i64 [%lsr.iv.next, %latch], [%n, %entry]"));
    assert!(printed.contains("%lsr.iv.next = add i64 %lsr.iv, -1"));
    assert!(printed.contains("call void @g(i64 %lsr.iv)"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn branching_entry_countdown_splits_preheader_then_rewrites() {
    let source = include_str!("fixtures/strength_reduce_branching_countdown.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(true));
    assert_eq!(x86_strength_reduce(function), Ok(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("br i1 %skip, label %done, label %loop.preheader"));
    assert!(printed.contains("%lsr.iv = phi i64 [%lsr.iv.next, %loop], [%n, %loop.preheader]"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn countdown_rewrites_each_distance_user() {
    let source = include_str!("fixtures/strength_reduce_two_calls.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if !function.declaration => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(true));
    assert_eq!(x86_strength_reduce(function), Ok(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert_eq!(printed.matches("call void @g(i64 %lsr.iv)").count(), 2);
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn countdown_supports_narrow_integer_widths() {
    for source in [
        include_str!("fixtures/strength_reduce_countdown_i16.ll"),
        include_str!("fixtures/strength_reduce_countdown_i32.ll"),
    ] {
        let mut module = llvm_parse::syntax::parse(source).unwrap();
        let function = module
            .items
            .iter_mut()
            .find_map(|item| match item {
                llparse::llvm_ir::syntax::Item::Function(function) if !function.declaration => {
                    Some(function)
                }
                _ => None,
            })
            .unwrap();
        assert_eq!(x86_strength_reduce(function), Ok(true));
        assert_eq!(x86_strength_reduce(function), Ok(false));
        let printed = llvm_print::syntax::print_module(&module);
        assert!(printed.contains("%lsr.iv = phi"));
        assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
    }
}

#[test]
fn local_use_rewrite_is_token_aware_and_atomic() {
    let source = "define i64 @f(i64 %x) {\nentry:\n  %z = add i64 %x, 1\n  %a = add i64 %z, 2\n  %ab = add i64 %a, 3\n  call void asm sideeffect \"literal %a\", \"\"()\n  ret i64 %a\n}\n";
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    let before = function.clone();
    assert!(replace_all_local_uses(function, "a", "%").is_err());
    assert_eq!(*function, before);
    assert_eq!(replace_all_local_uses(function, "a", "%z").unwrap(), 2);
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%a = add i64 %z, 2"));
    assert!(printed.contains("%ab = add i64 %z, 3"));
    assert!(printed.contains("literal %a"));
    assert!(printed.contains("ret i64 %z"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn simple_scalar_gep_is_prepared_inside_loop() {
    let source = include_str!("fixtures/strength_reduce_gep_loop.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module_with_default(
        &module,
        llparse::llvm_passes::X86_DEFAULT_DATA_LAYOUT,
    )
    .unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert_eq!(
        x86_strength_reduce_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 4"));
    assert!(printed.contains("%a = getelementptr i8, ptr %p, i64 %gep.prep.0"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn narrow_inbounds_gep_sign_extends_before_scaling() {
    let source = include_str!("fixtures/strength_reduce_gep_flags.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert_eq!(
        x86_strength_reduce_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%gep.prep.0 = sext i32 %i to i64"));
    assert!(printed.contains("%gep.prep.1 = mul nsw i64 %gep.prep.0, 8"));
    assert!(printed.contains("%a = getelementptr i8, ptr %p, i64 %gep.prep.1"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn aggregate_gep_combines_struct_and_array_offsets() {
    let source = include_str!("fixtures/strength_reduce_aggregate_gep.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module_with_default(
        &module,
        llparse::llvm_passes::X86_DEFAULT_DATA_LAYOUT,
    )
    .unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert_eq!(
        x86_strength_reduce_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 40"));
    assert!(printed.contains("%gep.prep.1 = getelementptr i8, ptr %p, i64 %gep.prep.0"));
    assert!(printed.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 24"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn scalar_gep_stage_rewrites_constant_expression_operands() {
    let source = "@a = global [4 x i64] zeroinitializer\ndefine ptr @f() {\nentry:\n  %q = getelementptr i8, ptr getelementptr inbounds ([4 x i64], ptr @a, i64 0, i64 2), i64 1\n  ret ptr %q\n}\n";
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module_with_default(
        &module,
        llparse::llvm_passes::X86_DEFAULT_DATA_LAYOUT,
    )
    .unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(prepare_scalar_geps_with_layout(function, &layout), Ok(true));
    assert_eq!(
        prepare_scalar_geps_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(
        printed.contains("%q = getelementptr i8, ptr getelementptr (i8, ptr @a, i64 16), i64 1")
    );
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn aggregate_gep_keeps_two_variable_terms_in_order() {
    let source = include_str!("fixtures/strength_reduce_two_indices.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert_eq!(
        x86_strength_reduce_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 24"));
    assert!(printed.contains("%gep.prep.2 = mul i64 %j, 4"));
    assert!(printed.contains("%a = getelementptr i8, ptr %gep.prep.1, i64 %gep.prep.2"));
}

#[test]
fn gep_preparation_keeps_names_unique_across_instructions() {
    let source = include_str!("fixtures/strength_reduce_gep_loop.ll").replace(
        "  store i32 1, ptr %a",
        "  %b = getelementptr i64, ptr %p, i64 %i\n  store i32 1, ptr %a\n  store i64 2, ptr %b",
    );
    let mut module = llvm_parse::syntax::parse(&source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%gep.prep.0 = mul i64 %i, 4"));
    assert!(printed.contains("%gep.prep.2 = mul i64 %i, 8"));
}

#[test]
fn zero_offset_gep_chain_uses_its_original_base() {
    let source = include_str!("fixtures/strength_reduce_zero_gep.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert_eq!(
        x86_strength_reduce_with_layout(function, &layout),
        Ok(false)
    );
    let printed = llvm_print::syntax::print_module(&module);
    assert!(!printed.contains("getelementptr"));
    assert!(printed.contains("store i32 1, ptr %p"));
}

#[test]
fn zero_offset_gep_can_alias_a_global() {
    let source = format!(
        "@g = global i32 0\n{}",
        include_str!("fixtures/strength_reduce_zero_gep.ll")
            .replace("define void @f(ptr %p, i1 %c)", "define void @f(i1 %c)")
            .replace("ptr %p, i64 0", "ptr @g, i64 0")
    );
    let mut module = llvm_parse::syntax::parse(&source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    assert!(llvm_print::syntax::print_module(&module).contains("store i32 1, ptr @g"));
}

#[test]
fn self_loop_with_shared_exit_gets_dedicated_exit() {
    let source = include_str!("fixtures/strength_reduce_exit_split.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) => Some(function),
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce(function), Ok(true));
    assert_eq!(x86_strength_reduce(function), Ok(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("body.loopexit:\n  br label %exit"));
    assert!(printed.contains("br i1 %c, label %body, label %body.loopexit"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn branching_entry_gets_a_dedicated_loop_preheader() {
    let source = include_str!("fixtures/strength_reduce_preheader.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    let before = function.clone();
    assert!(x86_strength_reduce(function).is_err());
    assert_eq!(*function, before);
    assert_eq!(split_self_loop_preheader(function), Some(true));
    assert_eq!(split_self_loop_preheader(function), Some(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("br i1 %skip, label %done, label %loop.preheader"));
    assert!(printed.contains("loop.preheader:\n  br label %loop"));
    assert!(printed.contains("%i = phi i64 [%next, %loop], [0, %loop.preheader]"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn exit_reads_a_loop_value_through_lcssa_phi() {
    let source = include_str!("fixtures/strength_reduce_lcssa.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(form_simple_lcssa(function), Some(true));
    assert_eq!(form_simple_lcssa(function), Some(false));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%i.next.lcssa = phi i64 [%i.next, %loop]"));
    assert!(printed.contains("%r = mul i64 %i.next.lcssa, 7"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn multiple_exit_uses_get_separate_lcssa_phis() {
    let source = include_str!("fixtures/strength_reduce_lcssa.ll")
        .replace("%r = mul i64 %i.next, 7", "%r = add i64 %i.next, %x");
    let mut module = llvm_parse::syntax::parse(&source).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(form_simple_lcssa(function), Some(true));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%x.lcssa = phi i64 [%x, %loop]"));
    assert!(printed.contains("%i.next.lcssa = phi i64 [%i.next, %loop]"));
    assert!(printed.contains("%r = add i64 %i.next.lcssa, %x.lcssa"));
}

#[test]
fn recognizes_integer_affine_recurrences() {
    let module =
        llvm_parse::syntax::parse(include_str!("fixtures/strength_reduce_countdown_i32.ll"))
            .unwrap();
    let function = module.function("f").unwrap();
    assert_eq!(
        simple_affine_recurrences(function),
        vec![AffineRecurrence {
            header: "loop".into(),
            preheader: "entry".into(),
            latch: "loop".into(),
            phi: "i".into(),
            update: "i.next".into(),
            bits: 32,
            start: "0".into(),
            step: 1,
        }]
    );
    let source = "define void @f(i64 %n) {\nentry:\n  br label %loop\nloop:\n  %i = phi i64 [%n, %entry], [%next, %loop]\n  %next = sub nsw i64 %i, 3\n  br label %loop\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    assert_eq!(
        simple_affine_recurrences(module.function("f").unwrap())[0].step,
        -3
    );
    let source = "define void @f(i64 %n) {\nentry:\n  br label %header\nheader:\n  %i = phi i64 [0, %entry], [%next, %latch]\n  %keep = icmp ult i64 %i, %n\n  br i1 %keep, label %latch, label %exit\nlatch:\n  %next = add i64 %i, 2\n  br label %header\nexit:\n  ret void\n}\n";
    let module = llvm_parse::syntax::parse(source).unwrap();
    assert_eq!(
        simple_affine_recurrences(module.function("f").unwrap()),
        vec![AffineRecurrence {
            header: "header".into(),
            preheader: "entry".into(),
            latch: "latch".into(),
            phi: "i".into(),
            update: "next".into(),
            bits: 64,
            start: "0".into(),
            step: 2,
        }]
    );
}

#[test]
fn scaled_store_address_uses_a_shift() {
    let source = include_str!("fixtures/strength_reduce_scaled_address.ll");
    let mut module = llvm_parse::syntax::parse(source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%lsr.shl = shl i64 %i, 2"));
    assert!(printed.contains("%scevgep = getelementptr i8, ptr %p, i64 %lsr.shl"));
    assert_eq!(llvm_parse::syntax::parse(&printed).unwrap(), module);
}

#[test]
fn scaled_load_address_uses_a_shift_without_add_flags() {
    let source = include_str!("fixtures/strength_reduce_scaled_address.ll")
        .replace("store i32 0, ptr %a", "%x = load i32, ptr %a")
        .replace("add nuw nsw", "add");
    let mut module = llvm_parse::syntax::parse(&source).unwrap();
    let layout = DataLayout::for_syntax_module(&module).unwrap();
    let function = module
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(function) if function.name == "f" => {
                Some(function)
            }
            _ => None,
        })
        .unwrap();
    assert_eq!(x86_strength_reduce_with_layout(function, &layout), Ok(true));
    let printed = llvm_print::syntax::print_module(&module);
    assert!(printed.contains("%x = load i32, ptr %scevgep"));
    assert!(printed.contains("%i.next = add i64 %i, 1"));
}
