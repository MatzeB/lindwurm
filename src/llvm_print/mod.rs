//! LLVM IR text output for the Rust LLVM module model.
use crate::llvm_ir::syntax::{BasicBlock, Function, Instruction, Item, Module};
use std::fmt::Write;
mod module;
pub use module::{print_module, print_module_unverified};

pub fn print_syntax_module(module: &Module) -> String {
    let mut out = String::new();
    if let Some(id) = &module.module_id {
        writeln!(out, "; ModuleID = {id}").unwrap();
    }
    for item in &module.items {
        match item {
            Item::Function(function) => out.push_str(&print_syntax_function(function)),
            Item::Directive(text)
            | Item::AttributeGroup(text)
            | Item::Metadata(text)
            | Item::Comdat(text)
            | Item::ModuleAsm(text)
            | Item::UseListOrder(text)
            | Item::Summary(text)
            | Item::Other(text) => {
                out.push_str(text);
                out.push('\n');
            }
            Item::TypeDefinition(def) => {
                out.push_str(&def.text);
                out.push('\n');
            }
            Item::Global(global) => {
                out.push_str(&global.text);
                out.push('\n');
            }
        }
    }
    out
}

pub fn print_syntax_function(function: &Function) -> String {
    let mut out = String::new();
    out.push_str(&function.header);
    out.push('\n');
    if !function.declaration {
        for block in &function.blocks {
            out.push_str(&print_syntax_block(block));
        }
        out.push_str(&function.trailer);
        out.push('\n');
    }
    out
}

pub fn print_syntax_block(block: &BasicBlock) -> String {
    let mut out = String::new();
    if let Some(label) = &block.label_text {
        out.push_str(label);
        out.push('\n');
    }
    for instruction in &block.instructions {
        out.push_str(&print_syntax_instruction(instruction));
    }
    out
}

pub fn print_syntax_instruction(instruction: &Instruction) -> String {
    let mut out = String::new();
    let mut quote = false;
    for (i, line) in instruction.text.lines().enumerate() {
        if i > 0 {
            out.push('\n');
        }
        if !quote {
            out.push_str("  ");
        }
        out.push_str(line);
        for byte in line.bytes() {
            if byte == b'"' {
                quote = !quote;
            }
        }
    }
    out.push('\n');
    out
}

/// Source-retaining printer for callers awaiting migration to linked LLVM IR.
pub mod syntax {
    pub use super::{
        print_syntax_block as print_block, print_syntax_function as print_function,
        print_syntax_instruction as print_instruction, print_syntax_module as print_module,
    };
}
