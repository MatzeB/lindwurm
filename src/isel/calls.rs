//! Classify callees, copy the attributes of calls and normalize the calls that builders make
//! (Python's `isel/calls.py`).
use super::Error;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::llvm_analysis::branch_probability::{FunctionAttribute, function_attributes};
use crate::llvm_ir;
use crate::llvm_ir::{Attribute, FunctionId, InstructionId, Module as LlvmModule, Type};
use crate::llvm_print::ValuePrinter;
use crate::mir::generic::{Fields, GenericProps, PropsKind};
use crate::mir::{
    Context as MirContext, DataValue, GenericOp, OperationProperties, Type as MirType,
};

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

    /// The attribute without needing the module's printer: flags, strings and integers.
    pub fn simple(attribute: &Attribute) -> Option<Self> {
        Some(match attribute {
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
            _ => return None,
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

/// The non-string function attributes of `function` as `(name, argument)` pairs, those LLVM
/// gives an intrinsic declared without any by its name.
pub fn function_attribute_pairs(
    llvm: &LlvmModule,
    function: FunctionId,
) -> Vec<(String, Option<String>)> {
    let Ok(attributes) = function_attributes(llvm, function) else {
        return Vec::new();
    };
    attributes
        .iter()
        .flat_map(|attribute| match attribute {
            FunctionAttribute::Declared(attribute) => attribute_pairs(&[attribute]),
            FunctionAttribute::Named(name, argument) => {
                vec![(name.to_string(), argument.map(str::to_string))]
            }
        })
        .collect()
}

/// What `call_order()` says of a call, or None for other instructions; the verifier asks the same
/// of the call it becomes (Python's `_call_order` of `isel/llvm2mir.py`).
pub fn call_order_of(
    llvm: &LlvmModule,
    instruction: InstructionId,
) -> Option<crate::isel::call_state::CallOrder> {
    use crate::isel::call_state::{CallOrder, call_order};
    let data = llvm.instruction(instruction).ok()?;
    if data.opcode != crate::llvm_ir::Opcode::Call {
        return None;
    }
    let Some(callee) = llvm.called_function(instruction).ok().flatten() else {
        return Some(CallOrder::Ordered);
    };
    let name = llvm
        .name(llvm.function(callee).ok()?.value)
        .ok()
        .flatten()
        .map(str::to_string);
    let mut attributes = function_attribute_pairs(llvm, callee);
    if let Ok(own) = llvm.call_attributes(instruction) {
        attributes.extend(attribute_pairs(&own));
    }
    let properties = data.call_properties()?;
    Some(call_order(
        name.as_deref(),
        &attributes,
        !properties.operand_bundles.is_empty(),
        properties.return_type == Type::Void,
    ))
}

/// A call with nothing to order: it needs no place in the state chain.
pub fn state_free_call(llvm: &LlvmModule, instruction: InstructionId) -> bool {
    call_order_of(llvm, instruction) == Some(crate::isel::call_state::CallOrder::Unordered)
}

/// A call that only reads memory and may run in parallel with other reads, or one of the target's
/// `memory_free_intrinsics`.
pub fn parallel_read_call(
    llvm: &LlvmModule,
    printer: &ValuePrinter<'_>,
    instruction: InstructionId,
    memory_free_intrinsics: &[&str],
) -> bool {
    let Ok(Some(attributes)) = direct_call_attributes(llvm, printer, instruction) else {
        return false;
    };
    let readonly = has(&attributes, "speculatable", None)
        && (has(&attributes, "memory", Some("read")) || has(&attributes, "readonly", None));
    if !readonly {
        // A target may recognize a register-only instruction even when LLVM omits speculatable.
        // Keep real state within the block and group it with neighboring reads.
        if memory_free_intrinsics.is_empty() || !has(&attributes, "memory", Some("none")) {
            return false;
        }
        let Some(name) = callee_name(llvm, instruction) else {
            return false;
        };
        if !memory_free_intrinsics.contains(&name.as_str()) {
            return false;
        }
    }
    has(&attributes, "willreturn", None)
        && has(&attributes, "nounwind", None)
        && has(&attributes, "nosync", None)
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

// What may be said of a call to the C library's functions, as LLVM's TargetLibraryInfo would.

/// The attributes of a function as (name, argument) pairs of the non-string ones; the argument
/// of `memory` is its effects as text when those are `none` or `read`.
fn attribute_pairs(attributes: &[&Attribute]) -> Vec<(String, Option<String>)> {
    attributes
        .iter()
        .filter_map(|attribute| match attribute {
            Attribute::String { .. } => None,
            Attribute::Memory(effects) => {
                let argument = match (effects.default, effects.locations.is_empty()) {
                    (crate::llvm_ir::MemoryAccess::None, true) => "none",
                    (crate::llvm_ir::MemoryAccess::Read, true) => "read",
                    _ => "other",
                };
                Some(("memory".to_string(), Some(argument.to_string())))
            }
            other => Some((other.kind()?.to_string(), None)),
        })
        .collect()
}

/// The non-string attributes of a call, as (name, argument text) pairs.
pub(crate) fn call_attribute_pairs(
    context: &crate::mir::Context,
    call: crate::ir::OperationId,
) -> Vec<(String, Option<String>)> {
    let Some(view) = crate::isel::rewrite::matchers::call_view(context, call) else {
        return Vec::new();
    };
    view.attributes
        .iter()
        .filter_map(|attribute| {
            let DataValue::Constructor(_, fields) = attribute else {
                return None;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            if field("is_string") == Some(&DataValue::Bool(true)) {
                return None;
            }
            let Some(DataValue::String(name)) = field("name") else {
                return None;
            };
            let argument = match field("argument") {
                Some(DataValue::String(text)) => Some(text.clone()),
                Some(DataValue::Number(n)) => Some(n.clone()),
                _ => None,
            };
            Some((name.clone(), argument))
        })
        .collect()
}

fn writes_no_memory(attributes: &[(String, Option<String>)]) -> bool {
    attributes.iter().any(|(name, argument)| {
        name == "readnone"
            || name == "readonly"
            || (name == "memory" && matches!(argument.as_deref(), Some("none" | "read")))
    })
}

pub(crate) fn declared_function(
    data: &crate::llvm_ir::Module,
    name: &str,
) -> Option<crate::llvm_ir::FunctionId> {
    let value = data.named_global(name.as_bytes())?;
    match data.value(value).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(function) => Some(function),
        _ => None,
    }
}

/// Whether a function with `attributes` (the text of its `attributes` entry) calls the C
/// library's function `name` as an ordinary function: `"no-builtins"` (clang's -fno-builtin) says
/// so for all of them, `"no-builtin-NAME"` (-fno-builtin-NAME) for one.
pub fn builtin_disabled(attributes: Option<&str>, name: &str) -> bool {
    attributes.is_some_and(|text| {
        text.contains("\"no-builtins\"") || text.contains(&format!("\"no-builtin-{name}\""))
    })
}

/// The name of the C library function a call calls, if it calls one of `function_type` as LLVM's
/// TargetLibraryInfo would recognize it: the callee has external linkage and that prototype, the
/// call is not `nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and the calling
/// function does not turn the builtin off.
pub fn library_function(
    context: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    caller: &crate::mir::MIFunction,
    call: crate::ir::OperationId,
    function_type: &crate::mir::LlvmType,
) -> Option<String> {
    use crate::isel::rewrite::matchers;
    let name = matchers::direct_callee(context, call)?;
    let view = matchers::call_view(context, call)?;
    if !view.bundles.is_empty() {
        return None;
    }
    let data = data?;
    let function = declared_function(data, name)?;
    let declaration = data.function(function).ok()?;
    if declaration.properties().linkage.is_local() {
        return None;
    }
    let declared = crate::mir::LlvmType::Function {
        result: Box::new(crate::mir::LlvmType::from_llvm(&declaration.return_type)?),
        parameters: declaration
            .arguments()
            .iter()
            .map(|&a| crate::mir::LlvmType::from_llvm(&data.value(a).ok()?.ty))
            .collect::<Option<_>>()?,
        variadic: declaration.variadic,
    };
    let crate::mir::Type::Llvm(text) = view.function_type else {
        return None;
    };
    if crate::mir::LlvmType::from_mir_text(text) != *function_type || declared != *function_type {
        return None;
    }
    if matchers::call_record(context, call)?.tail_kind
        == crate::mir::generic::TailCallKind::Musttail
    {
        return None;
    }
    let attributes = call_attribute_pairs(context, call);
    let has = |attributes: &[(String, Option<String>)], name: &str| {
        attributes.iter().any(|(n, _)| n == name)
    };
    if has(&attributes, "strictfp") {
        return None;
    }
    let callee_attributes = attribute_pairs(&data.function_attributes(function).ok()?);
    if has(&attributes, "nobuiltin")
        || (has(&callee_attributes, "nobuiltin") && !has(&attributes, "builtin"))
    {
        return None;
    }
    if builtin_disabled(caller.attributes.as_deref(), name) {
        return None;
    }
    Some(name.to_string())
}

/// Whether a direct call may write memory, by its attributes and its callee's.
pub fn call_writes_memory(
    context: &crate::mir::Context,
    data: Option<&crate::llvm_ir::Module>,
    call: crate::ir::OperationId,
) -> bool {
    let attributes = call_attribute_pairs(context, call);
    if writes_no_memory(&attributes) {
        return false;
    }
    let callee = crate::isel::rewrite::matchers::direct_callee(context, call);
    let declared = data.zip(callee).and_then(|(data, name)| {
        let function = declared_function(data, name)?;
        Some(attribute_pairs(&data.function_attributes(function).ok()?))
    });
    !declared.is_some_and(|a| writes_no_memory(&a))
}

/// The record of a call made from builder fields, rejecting unknown ones (Python's
/// `build_call_properties()`). A builtin call of the callee `source` names keeps the attributes
/// of that callee.
pub fn build_call_properties(
    op: GenericOp,
    mut fields: Fields,
    source: Option<&GenericProps>,
) -> Result<GenericProps, String> {
    if op == GenericOp::BuiltinCall
        && let Some(GenericProps::BuiltinCall(old_call)) = source
        && fields.0.get("callee_name") == Some(&DataValue::String(old_call.callee_name.clone()))
    {
        for (name, value) in GenericProps::BuiltinCall(old_call.clone()).to_attributes() {
            if matches!(
                name,
                "callee_return_attributes" | "callee_argument_attributes"
            ) {
                fields.0.entry(name.to_string()).or_insert(value);
            }
        }
    }
    GenericProps::from_attributes(op.info().props, fields.0)
}

/// Build a callee-first call at the end of `block` and specialize a builtin target (Python's
/// `build_call()`): `ty` is the type of its result, `void` for none.
pub fn build_call(
    context: &mut MirContext,
    data: Option<&LlvmModule>,
    block: BlockId,
    ty: impl crate::isel::generic_build::ResultType,
    operands: &[ValueId],
    properties: GenericProps,
) -> Result<OperationId, String> {
    let ty = ty.result_type();
    let operation = crate::mir::new_mi_operation(
        context,
        block,
        GenericOp::Call,
        crate::mir::OperationProperties::new(properties),
    );
    for &value in operands {
        crate::mir::add_mi_operand(context, operation, Some(value), None);
    }
    if ty != MirType::Llvm("void".into()) {
        context.add_result(operation, ty);
    }
    specialize_call(context, data, operation)?;
    Ok(operation)
}

/// The attributes of a declared function's return value and parameters as MIR keeps them.
pub(crate) fn declared_attributes(
    data: &llvm_ir::Module,
    function: llvm_ir::FunctionId,
) -> Result<(Vec<PyAttribute>, Vec<Vec<PyAttribute>>), String> {
    let declaration = data.function(function).map_err(|e| format!("{e:?}"))?;
    let mut printer = None;
    let mut convert = |attributes: &[llvm_ir::Attribute]| -> Result<Vec<PyAttribute>, String> {
        attributes
            .iter()
            .map(|attribute| match PyAttribute::simple(attribute) {
                Some(simple) => Ok(simple),
                None => {
                    if printer.is_none() {
                        printer = Some(ValuePrinter::new(data).map_err(|e| format!("{e:?}"))?);
                    }
                    PyAttribute::from_llvm(printer.as_ref().unwrap(), attribute)
                        .map_err(|e| e.to_string())
                }
            })
            .collect()
    };
    let returned = convert(declaration.return_attributes())?;
    let mut parameters = Vec::new();
    for index in 0..declaration.arguments().len() {
        parameters.push(convert(
            declaration.argument_attributes(index).unwrap_or(&[]),
        )?);
    }
    Ok((returned, parameters))
}

/// Finish a call made by a builder. A call whose callee is an intrinsic becomes a builtin call:
/// the callee operand goes, its name and the attributes of its declaration become fields. Then
/// the number of arguments is what remains of the operands.
pub fn specialize_call(
    context: &mut MirContext,
    data: Option<&llvm_ir::Module>,
    operation: OperationId,
) -> Result<(), String> {
    let opcode = context.opcode(operation);
    if opcode == GenericOp::Call.id()
        && let Some(callee) = matchers::callee_name(context, operation)
        && callee.starts_with("llvm.")
    {
        let old = matchers::call_record(context, operation)
            .expect("a call record")
            .clone();
        let mut fields = Fields::default();
        for (name, value) in GenericProps::from(old).to_attributes() {
            fields.0.insert(name.to_string(), value);
        }
        // The bundles' operand positions lose the callee.
        if let Some(DataValue::Tuple(bundles)) = fields.0.get_mut("bundles") {
            for bundle in bundles {
                if let DataValue::Constructor(_, parts) = bundle {
                    for (name, value) in parts {
                        if matches!(name.as_str(), "start" | "end")
                            && let DataValue::Number(n) = value
                        {
                            *value =
                                DataValue::Number((n.parse::<i64>().unwrap_or(1) - 1).to_string());
                        }
                    }
                }
            }
        }
        fields.set("callee_name", callee.clone());
        if let Some(data) = data
            && let Some(value) = data.named_global(callee.as_bytes())
            && let llvm_ir::ValueKind::Function(function) =
                data.value(value).map_err(|e| format!("{e:?}"))?.kind
        {
            let (returned, parameters) = declared_attributes(data, function)?;
            fields.set_if("callee_return_attributes", !returned.is_empty(), || {
                attributes_data(&returned)
            });
            fields.set_if(
                "callee_argument_attributes",
                parameters.iter().any(|p| !p.is_empty()),
                || DataValue::Tuple(parameters.iter().map(|p| attributes_data(p)).collect()),
            );
        }
        let rebuilt = GenericProps::from_attributes(PropsKind::BuiltinCall, fields.0)?;
        let properties = context
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties");
        properties.generic = rebuilt;
        context.set_operation_name(operation, GenericOp::BuiltinCall.id());
        crate::mir::remove_mi_operands(context, operation, 0, 1);
    }
    let opcode = context.opcode(operation);
    let Some(op) =
        GenericOp::from_id(opcode).filter(|&op| crate::isel::rewrite::builder::call_record(op))
    else {
        return Ok(());
    };
    let data_inputs = matchers::data_inputs(context, operation).len();
    let arguments = data_inputs - usize::from(!matchers::is_special_call(opcode));
    let properties = context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties");
    let _ = op;
    match &mut properties.generic {
        GenericProps::Call(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        GenericProps::BuiltinCall(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        GenericProps::InlineAsmCall(c) if c.num_arguments < 0 => c.num_arguments = arguments as i64,
        _ => {}
    }
    Ok(())
}

/// Whether the call site or its direct callee promises a nonlocal return (`returns_twice`).
pub fn call_returns_twice(
    context: &crate::mir::Context,
    data: Option<&LlvmModule>,
    call: OperationId,
) -> bool {
    use crate::mir::DataValue;
    let named = |attributes: &[DataValue]| {
        attributes.iter().any(|attribute| {
            let DataValue::Constructor(_, fields) = attribute else {
                return false;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            field("name") == Some(&DataValue::String("returns_twice".into()))
                && field("is_string") != Some(&DataValue::Bool(true))
        })
    };
    if matchers::call_view(context, call).is_some_and(|view| named(view.attributes)) {
        return true;
    }
    let ir_named = |attributes: &[&crate::llvm_ir::Attribute]| {
        attributes
            .iter()
            .any(|a| a.kind().is_some_and(|k| k.to_string() == "returns_twice"))
    };
    if let GenericProps::BuiltinCall(record) = matchers::generic(context, call) {
        return crate::llvm_ir::IntrinsicAttributes::lookup(&record.callee_name).is_some_and(
            |intrinsic| ir_named(&intrinsic.function_attributes().iter().collect::<Vec<_>>()),
        );
    }
    let Some(data) = data else {
        return false;
    };
    let Some(name) = matchers::direct_callee(context, call) else {
        return false;
    };
    let Some(global) = data.named_global(name.as_bytes()) else {
        return false;
    };
    match data.value(global).map(|v| v.kind) {
        Ok(crate::llvm_ir::ValueKind::Function(id)) => data
            .function_attributes(id)
            .is_ok_and(|attributes| ir_named(&attributes)),
        _ => false,
    }
}
