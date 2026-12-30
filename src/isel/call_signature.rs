//! Call argument types and attributes from both the site and the declaration.
use crate::bytes::ByteStrExt;
use crate::ir::OperationId;
use crate::isel::rewrite::matchers;
use crate::llvm_ir::Function;
use crate::mir::{DataValue, LlvmType, Type};
/// The types a call passes its arguments as. An operand has its type but for an extended narrow
/// integer, which is 32 bits wide by then: that one has its parameter's type, as preserve_none
/// chooses registers by width.
pub(crate) fn call_argument_types(
    cx: &crate::mir::Context,
    call: OperationId,
    view: &matchers::CallView<'_>,
) -> Vec<LlvmType> {
    let mut types: Vec<LlvmType> = matchers::call_arguments(cx, call)
        .iter()
        .map(|&argument| matchers::value_type(cx, argument))
        .collect();
    if let Type::Llvm(text) = view.function_type
        && let LlvmType::Function { parameters, .. } = LlvmType::from_mir_text(text)
    {
        // A variadic call has more arguments than parameters.
        for (ty, parameter) in types.iter_mut().zip(parameters) {
            if matches!(parameter, LlvmType::Integer(..32)) && matches!(ty, LlvmType::Integer(_)) {
                *ty = parameter;
            }
        }
    }
    types
}

/// The name and whether it is a string attribute, of each attribute.
pub(crate) type Names = Vec<(String, bool)>;

pub(crate) fn llvm_names(attributes: &[crate::llvm_ir::Attribute]) -> Names {
    attributes
        .iter()
        .map(|a| match a {
            crate::llvm_ir::Attribute::String { name, .. } => (name.to_text(), true),
            other => (
                other.kind().map(|k| k.to_string()).unwrap_or_default(),
                false,
            ),
        })
        .collect()
}

/// The names of a call's attributes.
pub(crate) fn data_names(attributes: &[DataValue]) -> Names {
    attributes
        .iter()
        .filter_map(|attribute| {
            let DataValue::Constructor(_, fields) = attribute else {
                return None;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            let Some(DataValue::String(name)) = field("name") else {
                return None;
            };
            let string = field("is_string") == Some(&DataValue::Bool(true));
            Some((name.to_text(), string))
        })
        .collect()
}

pub(crate) fn call_argument_attributes(
    view: &matchers::CallView<'_>,
    callee_function: Option<&Function>,
    index: usize,
) -> Names {
    let mut names = view
        .argument_attributes
        .get(index)
        .map_or(Vec::new(), |a| data_names(a));
    if let Some(f) = callee_function {
        names.extend(llvm_names(f.argument_attributes(index).unwrap_or(&[])));
    }
    names
}
pub(crate) fn call_return_attributes(
    view: &matchers::CallView<'_>,
    callee_function: Option<&Function>,
) -> Names {
    let mut return_attribute_names = data_names(view.return_attributes);
    if let Some(f) = callee_function {
        return_attribute_names.extend(llvm_names(f.return_attributes()));
    }
    return_attribute_names
}
