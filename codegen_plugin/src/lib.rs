//! The Rust backend behind LLVM's code generation plug-in interface,
//! `llvm/include/llvm/Plugins/CodeGenPlugin.h`: Clang or LLD writes the module as LLVM IR text,
//! calls [`llvmCodeGenPluginV1`], and assembles the assembly it gets back with LLVM MC.

use std::ffi::{CStr, c_char, c_int};

use llparse::driver::{self, Options};
use llparse::x86::policy::ObjectFormat;

/// `enum LLVMCodeGenPluginResult`.
const LLVM_CODEGEN_PLUGIN_ERROR: c_int = 0;
const LLVM_CODEGEN_PLUGIN_ASSEMBLY: c_int = 1;

/// `LLVMCodeGenPluginInputV1`, field for field. The strings belong to the caller and live
/// only during the call.
#[repr(C)]
pub struct LLVMCodeGenPluginInputV1 {
    pub ir_path: *const c_char,
    pub output_path: *const c_char,
    pub cpu: *const c_char,
    pub features: *const c_char,
    pub abi: *const c_char,
    /// Empty for the target default.
    pub float_abi: *const c_char,
    pub relocation_model: *const c_char,
    pub code_model: *const c_char,
    /// 0 through 3.
    pub opt_level: u32,
    pub use_emulated_tls: u32,
    pub use_tls_descriptors: u32,
    /// Only assembly is accepted; otherwise an ELF object would do too. This plug-in always
    /// returns assembly.
    pub require_assembly: u32,
}

/// The entry point. Calls may overlap (ThinLTO): each compile runs on a thread of its own and
/// keeps its state there. A panic is reported as a failure, never unwound into the caller.
///
/// # Safety
///
/// `input` points to a valid `LLVMCodeGenPluginInputV1` whose strings are NUL-terminated (or
/// null) for the duration of the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn llvmCodeGenPluginV1(input: *const LLVMCodeGenPluginInputV1) -> c_int {
    let outcome = std::panic::catch_unwind(|| {
        // SAFETY: the caller's contract above.
        let input = unsafe { input.as_ref() }.ok_or("no input")?;
        unsafe { generate(input) }
    });
    match outcome {
        Ok(Ok(())) => LLVM_CODEGEN_PLUGIN_ASSEMBLY,
        Ok(Err(message)) => {
            eprintln!("llparse code generation plug-in: {message}");
            LLVM_CODEGEN_PLUGIN_ERROR
        }
        // The panic hook has printed the message.
        Err(_) => {
            eprintln!("llparse code generation plug-in: internal error");
            LLVM_CODEGEN_PLUGIN_ERROR
        }
    }
}

/// A string of the input; null reads as empty.
///
/// # Safety
///
/// `pointer` is null or a NUL-terminated string.
unsafe fn text<'a>(pointer: *const c_char, field: &str) -> Result<&'a str, String> {
    if pointer.is_null() {
        return Ok("");
    }
    // SAFETY: the caller's contract.
    unsafe { CStr::from_ptr(pointer) }
        .to_str()
        .map_err(|_| format!("{field} is not UTF-8"))
}

/// # Safety
///
/// The strings of `input` are null or NUL-terminated.
unsafe fn generate(input: &LLVMCodeGenPluginInputV1) -> Result<(), String> {
    let (ir_path, output_path, relocation_model, code_model) = unsafe {
        (
            text(input.ir_path, "IRPath")?,
            text(input.output_path, "OutputPath")?,
            text(input.relocation_model, "RelocationModel")?,
            text(input.code_model, "CodeModel")?,
        )
    };
    if ir_path.is_empty() || output_path.is_empty() {
        return Err("IRPath and OutputPath are required".into());
    }
    // What the IR does not say reliably: TLS lowering, and the machine's relocation and code
    // models. The module's own flags ("PIC Level", "PIE Level") decide position independence,
    // as for `cg_test`; the CPU, features and optimization level come with each function's
    // attributes.
    if input.use_emulated_tls != 0 {
        return Err("emulated TLS is not supported".into());
    }
    if !matches!(relocation_model, "" | "static" | "pic") {
        return Err(format!(
            "relocation model {relocation_model} is not supported"
        ));
    }
    if !matches!(code_model, "" | "small") {
        return Err(format!(
            "code model {code_model} is not supported (only small)"
        ));
    }
    let text = std::fs::read_to_string(ir_path).map_err(|e| format!("{ir_path}: {e}"))?;
    let mut options = Options::default();
    // `cg_test --object-format=elf [--enable-tlsdesc]`: the interface is for ELF targets.
    options.selection.policy.object_format = Some(ObjectFormat::Elf);
    options.selection.policy.tls_descriptors = input.use_tls_descriptors != 0;
    let assembly = driver::compile(ir_path, &text, &options).map_err(|e| e.to_string())?;
    std::fs::write(output_path, assembly).map_err(|e| format!("{output_path}: {e}"))
}
