//! Classify callees and copy the attributes of calls (Python's `isel/calls.py`).
use super::Error;
use crate::llvm_analysis::branch_probability::{FunctionAttribute, function_attributes};
use crate::llvm_ir::{Attribute, FunctionId, InstructionId, Module as LlvmModule, Type};
use crate::llvm_print::ValuePrinter;
use crate::mir::DataValue;

/// The argument of an attribute in Python's model: a type, an integer, the captured text of
/// a parenthesized argument, or nothing.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Argument {
    None,
    Integer(String),
    Text(String),
    Type(String),
}

/// Python's `Attribute(name, argument, is_string)`.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct PyAttribute {
    pub name: String,
    pub argument: Argument,
    pub is_string: bool,
}

impl PyAttribute {
    pub fn from_llvm(printer: &ValuePrinter<'_>, attribute: &Attribute) -> Result<Self, Error> {
        Ok(match attribute {
            Attribute::String { name, value } => Self {
                name: String::from_utf8_lossy(name).into_owned(),
                argument: value.as_ref().map_or(Argument::None, |v| {
                    Argument::Text(String::from_utf8_lossy(v).into_owned())
                }),
                is_string: true,
            },
            Attribute::Flag(kind) => Self {
                name: kind.to_string(),
                argument: Argument::None,
                is_string: false,
            },
            Attribute::Integer { kind, value } => Self {
                name: kind.to_string(),
                argument: Argument::Integer(value.to_string()),
                is_string: false,
            },
            Attribute::Type { kind, ty } => Self {
                name: kind.to_string(),
                argument: Argument::Type(printer.type_text(ty)?),
                is_string: false,
            },
            other => {
                // The captured text between the parentheses of the written form.
                let written = printer.attribute_text(other)?;
                let name = other.kind().map(|k| k.to_string()).unwrap_or_default();
                let argument = written
                    .find('(')
                    .and_then(|open| {
                        written
                            .rfind(')')
                            .map(|close| written[open + 1..close].to_string())
                    })
                    .map_or(Argument::None, Argument::Text);
                Self {
                    name,
                    argument,
                    is_string: false,
                }
            }
        })
    }

    pub fn to_data(&self) -> DataValue {
        let argument = match &self.argument {
            Argument::None => DataValue::Null,
            Argument::Integer(n) => DataValue::Number(n.clone()),
            Argument::Text(t) => DataValue::String(t.clone()),
            Argument::Type(t) => DataValue::Type(crate::mir::Type::Llvm(t.clone())),
        };
        DataValue::Constructor(
            "Attribute".into(),
            vec![
                ("name".into(), DataValue::String(self.name.clone())),
                ("argument".into(), argument),
                ("is_string".into(), DataValue::Bool(self.is_string)),
            ],
        )
    }

    fn key(&self) -> (String, Argument) {
        (self.name.clone(), self.argument.clone())
    }
}

pub fn attributes_data(attributes: &[PyAttribute]) -> DataValue {
    DataValue::Tuple(attributes.iter().map(PyAttribute::to_data).collect())
}

/// The non-string attributes of a direct call without operand bundles, its own and its
/// callee's, for an intrinsic declared without any those LLVM gives it by its name; `None`
/// for other instructions.
pub fn direct_call_attributes(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
) -> Result<Option<Vec<(String, Argument)>>, Error> {
    let data = llvm.instruction(instruction)?;
    if data.opcode != crate::llvm_ir::Opcode::Call {
        return Ok(None);
    }
    let Some(properties) = data.call_properties() else {
        return Ok(None);
    };
    if !properties.operand_bundles.is_empty() {
        return Ok(None);
    }
    let Some(callee) = llvm.called_function(instruction)? else {
        return Ok(None);
    };
    let mut result = Vec::new();
    for attribute in function_attributes(llvm, callee)? {
        let py = match attribute {
            FunctionAttribute::Declared(attribute) => PyAttribute::from_llvm(printer, &attribute)?,
            FunctionAttribute::Named(name, argument) => PyAttribute {
                name: name.to_string(),
                argument: argument.map_or(Argument::None, |a| Argument::Text(a.to_string())),
                is_string: false,
            },
        };
        if !py.is_string {
            result.push(py.key());
        }
    }
    for attribute in llvm.call_attributes(instruction)? {
        let py = PyAttribute::from_llvm(printer, attribute)?;
        if !py.is_string {
            result.push(py.key());
        }
    }
    Ok(Some(result))
}

fn has(attributes: &[(String, Argument)], name: &str, argument: Option<&str>) -> bool {
    attributes.iter().any(|(n, a)| {
        n == name
            && match (argument, a) {
                (None, Argument::None) => true,
                (Some(text), Argument::Text(t)) => text == t,
                _ => false,
            }
    })
}

/// A call whose result depends on its arguments only: it needs no place in the state chain.
pub fn state_free_call(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
) -> bool {
    let Ok(Some(attributes)) = direct_call_attributes(llvm, printer, instruction) else {
        return false;
    };
    has(&attributes, "speculatable", None)
        && has(&attributes, "willreturn", None)
        && has(&attributes, "nounwind", None)
        && (has(&attributes, "memory", Some("none")) || has(&attributes, "readnone", None))
}

/// A call that only reads memory and may run in parallel with other reads.
pub fn parallel_read_call(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
) -> bool {
    let Ok(Some(attributes)) = direct_call_attributes(llvm, printer, instruction) else {
        return false;
    };
    has(&attributes, "speculatable", None)
        && has(&attributes, "willreturn", None)
        && has(&attributes, "nounwind", None)
        && has(&attributes, "nosync", None)
        && (has(&attributes, "memory", Some("read")) || has(&attributes, "readonly", None))
}

/// The function a call names directly.
pub fn direct_callee(llvm: &LlvmModule, instruction: InstructionId) -> Option<FunctionId> {
    llvm.called_function(instruction).ok().flatten()
}

/// The name of the callee, when it is a function.
pub fn callee_name(llvm: &LlvmModule, instruction: InstructionId) -> Option<String> {
    let function = direct_callee(llvm, instruction)?;
    let value = llvm.function(function).ok()?.value;
    llvm.name(value).ok().flatten().map(str::to_string)
}

/// Whether the callee is an intrinsic: a name in LLVM's reserved namespace.
pub fn is_intrinsic(llvm: &LlvmModule, instruction: InstructionId) -> bool {
    callee_name(llvm, instruction).is_some_and(|name| name.starts_with("llvm."))
}

pub fn function_type_text(printer: &ValuePrinter<'_>, ty: &Type) -> Result<String, Error> {
    Ok(printer.type_text(ty)?)
}
