use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|&(id, _)| module.name_str(id).unwrap() == Some(name))
        .unwrap()
        .0
}

fn instruction(module: &Module, name: &str) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(named(module, name)).unwrap().kind else {
        panic!()
    };
    id
}

fn result(module: &Module, id: InstructionId) -> ValueId {
    module.instruction(id).unwrap().result.unwrap()
}

fn unchanged(module: &Module, query: impl FnOnce()) {
    let before = format!("{module:?}");
    query();
    assert_eq!(format!("{module:?}"), before);
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn instruction_pointer_walks_stop_at_offsets_dynamic_indices_and_integer_casts() {
    let module = llvm_parse::parse_module("define ptr @f(ptr %p, i64 %i) {\nentry:\n %zero = getelementptr i8, ptr %p, i64 0\n %cast = bitcast ptr %zero to ptr\n %as = addrspacecast ptr %cast to ptr addrspace(1)\n %back = addrspacecast ptr addrspace(1) %as to ptr\n %offset = getelementptr i8, ptr %back, i64 1\n %dynamic = getelementptr i8, ptr %back, i64 %i\n %integer = ptrtoint ptr %back to i64\n %pointer = inttoptr i64 %integer to ptr\n ret ptr %pointer\n}\n").unwrap();
    unchanged(&module, || {
        let p = named(&module, "p");
        for name in ["zero", "cast", "as", "back"] {
            assert_eq!(module.strip_pointer_casts(named(&module, name)), Ok(p));
            assert_eq!(
                module.strip_pointer_casts_and_aliases(named(&module, name)),
                Ok(p)
            );
        }
        for name in ["offset", "dynamic", "integer", "pointer", "i"] {
            let value = named(&module, name);
            assert_eq!(module.strip_pointer_casts(value), Ok(value));
        }
        assert_eq!(
            module.strip_pointer_casts_same_representation(named(&module, "cast")),
            Ok(p)
        );
        for name in ["as", "back"] {
            let value = named(&module, name);
            assert_eq!(
                module.strip_pointer_casts_same_representation(value),
                Ok(value)
            );
        }
    });
}

#[test]
fn constant_pointer_walks_follow_aliases_only_when_requested_and_keep_ifuncs() {
    let mut module = llvm_parse::parse_module("@data = global i8 0\n@a = alias i8, ptr @data\n@b = alias i8, ptr getelementptr (i8, ptr @a, i64 0)\n@dynamic = ifunc void (), ptr @resolver\ndefine ptr @resolver() {\nentry:\n ret ptr null\n}\n").unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let b = named(&module, "b");
    let cast = module
        .add_cast_constant(Type::Pointer { address_space: 1 }, Opcode::AddrSpaceCast, b)
        .unwrap();
    let back = module
        .add_cast_constant(ptr, Opcode::AddrSpaceCast, cast)
        .unwrap();
    unchanged(&module, || {
        assert_eq!(module.strip_pointer_casts(back), Ok(b));
        assert_eq!(
            module.strip_pointer_casts_same_representation(back),
            Ok(back)
        );
        assert_eq!(
            module.strip_pointer_casts_and_aliases(back),
            Ok(named(&module, "data"))
        );
        let dynamic = named(&module, "dynamic");
        assert_eq!(module.strip_pointer_casts_and_aliases(dynamic), Ok(dynamic));
    });
}

#[test]
fn returned_arguments_resolve_call_chains_but_not_alias_or_mismatched_prototypes() {
    let module = llvm_parse::parse_module("define ptr @id(ptr returned %x) {\nentry:\n ret ptr %x\n}\ndeclare ptr @plain(ptr)\n@alias = alias ptr (ptr), ptr @id\ndefine ptr @f(ptr %p, ptr %q, ptr %fp) {\nentry:\n %inherited = call ptr @id(ptr %p)\n %explicit = call ptr @plain(ptr returned %inherited) [\"deopt\"(ptr %q)]\n %indirect = call ptr %fp(ptr returned %explicit)\n %through_alias = call ptr @alias(ptr %p)\n %mismatch = call ptr @id(ptr %p, ptr %q)\n %ordinary = call ptr @plain(ptr %p) [\"deopt\"(ptr %q)]\n ret ptr %indirect\n}\n").unwrap();
    unchanged(&module, || {
        for (name, argument) in [
            ("inherited", "p"),
            ("explicit", "inherited"),
            ("indirect", "explicit"),
        ] {
            let id = instruction(&module, name);
            assert_eq!(
                module.call_returned_argument(id),
                Ok(Some(named(&module, argument)))
            );
            assert_eq!(
                module.strip_pointer_casts(result(&module, id)),
                Ok(named(&module, "p"))
            );
        }
        for name in ["through_alias", "mismatch", "ordinary"] {
            let id = instruction(&module, name);
            assert_eq!(module.call_returned_argument(id), Ok(None));
            assert_eq!(
                module.strip_pointer_casts(result(&module, id)),
                Ok(result(&module, id))
            );
        }
    });
}

#[test]
fn returned_argument_queries_cover_invoke_and_callbr() {
    let module = llvm_parse::parse_module("declare ptr @id(ptr returned)\ndeclare i32 @personality(...)\ndefine ptr @f(ptr %p) personality ptr @personality {\nentry:\n %inv = invoke ptr @id(ptr %p) to label %normal unwind label %exception\nnormal:\n %cb = callbr ptr asm \"\", \"=r,0,!i\"(ptr returned %p) to label %done [label %indirect]\ndone:\n ret ptr %cb\nindirect:\n ret ptr %p\nexception:\n %lp = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %lp\n}\n").unwrap();
    unchanged(&module, || {
        for name in ["inv", "cb"] {
            let id = instruction(&module, name);
            assert_eq!(
                module.call_returned_argument(id),
                Ok(Some(named(&module, "p")))
            );
            assert_eq!(
                module.strip_pointer_casts(result(&module, id)),
                Ok(named(&module, "p"))
            );
        }
    });
}

#[test]
fn native_staged_links_cycles_and_handles_are_checked_without_mutation() {
    let mut module = Module::new();
    let ptr = Type::Pointer { address_space: 0 };
    let f = module.add_function_with_type("f", ptr.clone()).unwrap();
    let block = module.append_block(f, None).unwrap();
    let cast = module
        .append_instruction(block, Opcode::BitCast, Some((ptr.clone(), None)), 1)
        .unwrap();
    let value = result(&module, cast);
    let slot = module.instruction(cast).unwrap().operands()[0];
    assert_eq!(module.strip_pointer_casts(value), Err(IrError::BrokenLink));
    module.set_operand(slot, value).unwrap();
    // Malformed cyclic instructions can be staged; queries must terminate.
    let before = format!("{module:?}");
    assert_eq!(module.strip_pointer_casts(value), Ok(value));
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        Module::new().strip_pointer_casts(value),
        Err(IrError::ForeignHandle)
    );
    module.drop_instruction_references(cast).unwrap();
    module.erase_instruction(cast).unwrap();
    assert_eq!(
        module.strip_pointer_casts(value),
        Err(IrError::InvalidHandle)
    );

    let alias = module
        .add_indirect_symbol(
            "a",
            IndirectSymbolKind::Alias,
            Type::Integer(8),
            ptr.clone(),
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let alias_value = module.indirect_symbol(alias).unwrap().value;
    assert_eq!(module.strip_pointer_casts(alias_value), Ok(alias_value));
    assert_eq!(
        module.strip_pointer_casts_and_aliases(alias_value),
        Err(IrError::BrokenLink)
    );
    let alias_slot = module.indirect_symbol(alias).unwrap().target;
    assert_eq!(
        module.set_operand(alias_slot, alias_value),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(
        module.strip_pointer_casts_and_aliases(alias_value),
        Err(IrError::BrokenLink)
    );
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    assert_eq!(module.strip_pointer_casts(zero), Ok(zero));
    // Source-level pointer vectors are not scalar pointer identities.
    let vector = module
        .add_constant_value(
            Type::Vector {
                count: 2,
                scalable: false,
                element: Box::new(ptr),
            },
            Constant::ZeroInitializer,
        )
        .unwrap();
    assert_eq!(module.strip_pointer_casts(vector), Ok(vector));
    assert_eq!(
        module.call_returned_argument(cast),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn returned_queries_prioritize_explicit_attributes_and_only_require_traversed_links() {
    let mut module = llvm_parse::parse_module("declare ptr @id(ptr returned, ptr)\ndeclare i64 @integer_id(i64 returned)\ndefine ptr @f(ptr %p, ptr %q, i64 %x) {\nentry:\n %explicit = call ptr @id(ptr %p, ptr returned %q) [\"deopt\"(ptr %p)]\n %inherited = call ptr @id(ptr %p, ptr %q)\n %integer = call i64 @integer_id(i64 %x)\n ret ptr %explicit\n}\n").unwrap();
    let explicit = instruction(&module, "explicit");
    let inherited = instruction(&module, "inherited");
    let integer = instruction(&module, "integer");
    unchanged(&module, || {
        assert_eq!(
            module.call_returned_argument(explicit),
            Ok(Some(named(&module, "q")))
        );
        assert_eq!(
            module.call_returned_argument(inherited),
            Ok(Some(named(&module, "p")))
        );
        assert_eq!(
            module.call_returned_argument(integer),
            Ok(Some(named(&module, "x")))
        );
        assert_eq!(
            module.strip_pointer_casts(result(&module, integer)),
            Ok(result(&module, integer))
        );
        assert_eq!(
            Module::new().call_returned_argument(explicit),
            Err(IrError::ForeignHandle)
        );
    });
    let operands = module
        .instruction(explicit)
        .unwrap()
        .call_operands()
        .unwrap();
    let callee = operands.callee;
    let selected = operands.arguments[1];
    let bundle = operands.bundle_inputs[0];
    module.clear_operand(bundle).unwrap();
    module.clear_operand(callee).unwrap();
    assert_eq!(
        module.call_returned_argument(explicit),
        Ok(Some(named(&module, "q")))
    );
    assert_eq!(
        module.strip_pointer_casts(result(&module, explicit)),
        Ok(named(&module, "q"))
    );
    module.clear_operand(selected).unwrap();
    assert_eq!(
        module.call_returned_argument(explicit),
        Err(IrError::BrokenLink)
    );
    let callee = module
        .instruction(inherited)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.clear_operand(callee).unwrap();
    assert_eq!(
        module.call_returned_argument(inherited),
        Err(IrError::BrokenLink)
    );
}

#[test]
fn phis_selects_freezes_and_nonzero_constant_geps_are_endpoints() {
    let module = llvm_parse::parse_module("@data = global i8 0\n@offset = global ptr getelementptr (i8, ptr @data, i64 1)\ndefine ptr @f(ptr %p, i1 %c) {\nentry:\n %selected = select i1 %c, ptr %p, ptr %p\n %frozen = freeze ptr %selected\n br label %end\nend:\n %joined = phi ptr [ %frozen, %entry ]\n ret ptr %joined\n}\n").unwrap();
    unchanged(&module, || {
        for name in ["selected", "frozen", "joined"] {
            let value = named(&module, name);
            assert_eq!(module.strip_pointer_casts_and_aliases(value), Ok(value));
        }
        let (_, global) = module
            .globals()
            .find(|(_, global)| module.name_str(global.value).unwrap() == Some("offset"))
            .unwrap();
        let gep = module
            .operand(global.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        assert_eq!(module.strip_pointer_casts_and_aliases(gep), Ok(gep));
    });
}

#[test]
fn native_construction_and_rauw_are_visible_to_pointer_queries() {
    let mut module = Module::new();
    let ptr = Type::Pointer { address_space: 0 };
    let f = module.add_function_with_type("f", ptr.clone()).unwrap();
    let p = module
        .add_argument(f, ptr.clone(), Some("p".into()))
        .unwrap();
    let q = module
        .add_argument(f, ptr.clone(), Some("q".into()))
        .unwrap();
    let block = module.append_block(f, Some("entry".into())).unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let gep = module
        .append_instruction_with_operands(
            block,
            Opcode::GetElementPtr,
            Some((ptr.clone(), Some("zero".into()))),
            InstructionData::GetElementPtr(Some(GepProperties {
                source_element_type: Type::Integer(8),
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            })),
            &[p, zero],
        )
        .unwrap();
    let cast = module
        .append_instruction_with_operands(
            block,
            Opcode::BitCast,
            Some((ptr, Some("cast".into()))),
            InstructionData::Cast(CastProperties::default()),
            &[result(&module, gep)],
        )
        .unwrap();
    let value = result(&module, cast);
    module
        .append_instruction_with_operands(
            block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[value],
        )
        .unwrap();
    unchanged(&module, || {
        assert_eq!(module.strip_pointer_casts(value), Ok(p));
        assert_eq!(
            module.call_returned_argument(cast),
            Err(IrError::InvalidCall)
        );
    });
    let uses = module.value(p).unwrap().uses().to_vec();
    module.replace_all_uses(p, q).unwrap();
    assert!(module.value(p).unwrap().uses().is_empty());
    assert_eq!(module.value(q).unwrap().uses(), uses);
    unchanged(&module, || {
        assert_eq!(module.strip_pointer_casts(value), Ok(q))
    });
}
