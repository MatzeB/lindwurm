//! Emit native schemas in a simple protocol for the compiled LLVM oracle.
use llparse::llvm_ir::{
    Attribute, IntrinsicAttributes, MemoryAccess, MemoryLocation, Type, TypeTable,
};
fn emit(index: u32, attributes: &[Attribute]) {
    for attribute in attributes {
        let value = match attribute {
            Attribute::Flag(_) => 0,
            Attribute::Captures(clauses)
                if clauses.len() == 1
                    && clauses[0].components == [llparse::llvm_ir::CaptureComponent::None] =>
            {
                0
            }
            Attribute::Integer { value, .. } => *value,
            Attribute::Memory(effects) => {
                let code = |access| match access {
                    MemoryAccess::None => 0,
                    MemoryAccess::Read => 1,
                    MemoryAccess::Write => 2,
                    MemoryAccess::ReadWrite => 3,
                };
                code(effects.access(MemoryLocation::Argument))
                    | code(effects.access(MemoryLocation::Inaccessible)) << 2
                    | code(effects.access(MemoryLocation::Errno)) << 4
                    | code(effects.default) << 6
            }
            Attribute::Range {
                bit_width,
                lower,
                upper,
            } => {
                println!("A\t{index}\trange\t{bit_width}:{lower}:{upper}");
                continue;
            }
            _ => panic!("unmodeled generated attribute: {attribute:?}"),
        };
        println!("A\t{index}\t{}\t{value}", attribute.kind().unwrap());
    }
}
fn main() {
    let bits = std::env::args()
        .nth(1)
        .map(|a| a.parse().unwrap())
        .unwrap_or(64);
    let ty = Type::Integer(bits);
    for schema in IntrinsicAttributes::all() {
        println!("F\t{}\t{}", schema.name(), schema.is_overloaded());
        emit(u32::MAX, &schema.function_attributes());
        emit(
            0,
            &schema.return_attributes(TypeTable::fixed(), &ty).unwrap(),
        );
        for index in schema.parameter_attribute_indices() {
            emit(
                u32::try_from(index + 1).unwrap(),
                &schema
                    .parameter_attributes(TypeTable::fixed(), index, &ty)
                    .unwrap(),
            );
        }
    }
}
