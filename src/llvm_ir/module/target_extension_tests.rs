use super::*;

fn extension(name: &str) -> Type {
    Type::TargetExt {
        name: name.as_bytes().to_vec(),
        type_parameters: vec![],
        int_parameters: vec![],
    }
}

#[test]
fn verification_rejects_illegal_zero_payload_even_with_valid_links() {
    for name in ["spirv.Image", "unknown_target_type"] {
        let mut module = Module::new();
        let value = module
            .add_constant_value(extension(name), Constant::Undef)
            .unwrap();
        module.verify().unwrap();
        module.values[value.slot()].constant = Some(Constant::ZeroInitializer);
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidConstant));
    }
}

#[test]
fn verification_rejects_illegal_global_storage_even_with_valid_links() {
    let mut module = Module::new();
    let global = module
        .add_global_declaration("g", extension("spirv.DeviceEvent"), false)
        .unwrap();
    module.verify().unwrap();
    let unknown = module.intern(extension("unknown_target_type"));
    module.globals[global.slot()].as_mut().unwrap().value_type = unknown;
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidType));
}
