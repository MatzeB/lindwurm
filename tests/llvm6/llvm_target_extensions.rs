use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn extension(name: &[u8]) -> Type {
    Type::TargetExt {
        name: name.to_vec(),
        type_parameters: vec![],
        int_parameters: vec![],
    }
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
}

#[test]
fn properties_distinguish_layout_zero_initializers_and_global_storage() {
    assert_eq!(Type::Integer(32).target_extension_info(), None);
    for (name, zero, global) in [
        (b"spirv.Image".as_slice(), false, true),
        (b"spirv.Image.extra".as_slice(), true, true),
        (b"spirv.DeviceEvent".as_slice(), true, true),
        (b"spirv.\xff".as_slice(), true, true),
        (b"aarch64.svcount".as_slice(), true, false),
        (b"aarch64.svcount.extra".as_slice(), false, false),
        (b"unknown_target_type".as_slice(), false, false),
    ] {
        let ty = extension(name);
        let info = ty.target_extension_info().unwrap();
        assert_eq!(info.has_zero_initializer, zero, "{name:?}");
        assert_eq!(info.can_be_global, global, "{name:?}");
        assert_eq!(ty.target_extension_layout(), Some(info.layout_type));
        assert_eq!(
            Constant::ZeroInitializer.fits_type(TypeTable::fixed(), &ty),
            zero
        );
        assert_eq!(
            llvm_parse::parse_literal_constant(TypeTable::fixed(), &ty, "zeroinitializer")
                .is_some(),
            zero
        );
        assert!(Constant::Undef.fits_type(TypeTable::fixed(), &ty));
        assert!(Constant::Poison.fits_type(TypeTable::fixed(), &ty));
    }
    let mut parameterized = extension(b"spirv.Image");
    let Type::TargetExt {
        type_parameters,
        int_parameters,
        ..
    } = &mut parameterized
    else {
        panic!()
    };
    type_parameters.extend([TypeRef::VOID, TypeRef::I32]);
    int_parameters.push(u32::MAX);
    assert_eq!(
        parameterized.target_extension_info(),
        extension(b"spirv.Image").target_extension_info()
    );
}

#[test]
fn native_construction_rejects_invalid_constants_and_globals_without_mutation() {
    let mut module = Module::new();
    for name in [b"spirv.Image".as_slice(), b"unknown_target_type".as_slice()] {
        let ty = extension(name);
        module.intern(ty.clone());
        let before = format!("{module:?}");
        assert_eq!(
            module.add_constant_value(ty.clone(), Constant::ZeroInitializer),
            Err(IrError::InvalidConstant)
        );
        assert_eq!(format!("{module:?}"), before);
        module
            .add_constant_value(ty.clone(), Constant::Undef)
            .unwrap();
        module.add_constant_value(ty, Constant::Poison).unwrap();
    }
    for name in [
        b"aarch64.svcount".as_slice(),
        b"unknown_target_type".as_slice(),
    ] {
        for definition in [false, true] {
            module.intern(extension(name));
            let before = format!("{module:?}");
            assert_eq!(
                module.add_global_with_properties(
                    "bad",
                    extension(name),
                    false,
                    definition,
                    GlobalProperties::default()
                ),
                Err(IrError::InvalidType)
            );
            assert_eq!(format!("{module:?}"), before);
        }
    }
    let ty = extension(b"spirv.DeviceEvent");
    let zero = module
        .add_constant_value(ty.clone(), Constant::ZeroInitializer)
        .unwrap();
    let global = module.add_global_definition("event", ty, false).unwrap();
    module
        .set_operand(module.global(global).unwrap().initializer.unwrap(), zero)
        .unwrap();
    let image = module
        .add_global_declaration("image", extension(b"spirv.Image"), false)
        .unwrap();
    assert_eq!(module.global_preferred_alignment(image), Ok(8));
    assert_eq!(module.value(zero).unwrap().uses().len(), 1);
    stable(&module);
}

#[test]
fn source_acceptance_agrees_with_llvm_target_properties() {
    for (name, zero, global) in [
        ("spirv.Image", false, true),
        ("spirv.DeviceEvent", true, true),
        ("aarch64.svcount", true, false),
        ("unknown_target_type", false, false),
    ] {
        for (kind, accepted) in [("zero", zero), ("undef", true), ("global", global)] {
            let ty = format!("target(\"{name}\")");
            let source = if kind == "global" {
                format!("@g = external global {ty}\n")
            } else {
                let value = if kind == "zero" {
                    "zeroinitializer"
                } else {
                    "undef"
                };
                format!("define void @f() {{ %x = freeze {ty} {value}\n ret void }}\n")
            };
            let parsed = llvm_parse::parse_module(&source);
            assert_eq!(parsed.is_ok(), accepted, "{name} {kind}: {parsed:?}");
            if let Ok(module) = parsed {
                stable(&module);
            }
        }
    }
}

#[test]
fn named_aliases_do_not_bypass_zero_and_global_properties() {
    let mut module = Module::new();
    for (name, target) in [("Image", "spirv.Image"), ("Unknown", "unknown_target_type")] {
        module
            .add_type_definition(name, Some(extension(target.as_bytes())))
            .unwrap();
        module.intern(Type::Named(name.into()));
        let before = format!("{module:?}");
        assert_eq!(
            module.add_constant_value(Type::Named(name.into()), Constant::ZeroInitializer),
            Err(IrError::InvalidConstant)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(
        module.add_global_declaration("bad", Type::Named("Unknown".into()), false),
        Err(IrError::InvalidType)
    );
    for source in [
        "%T = type target(\"spirv.Image\")\ndefine void @f() { %x = freeze %T zeroinitializer\n ret void }\n",
        "@g = external global %T\n%T = type target(\"unknown_target_type\")\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err());
    }
}
