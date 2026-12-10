//! Making machine instructions with `MachineBuilder`.
use llparse::ir::{BlockId, ValueId};
use llparse::mir::{Module, StackObject, Type};
use llparse::x86::builder::{Address, MachineBuilder};
use llparse::x86::instructions::*;
use llparse::x86::operands::{AddressTarget, CondCode, ConstantAddress, Relocation};

const BASE: &str = "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128\"\nx = import x86\nfunc @f {\n  ^entry(%s:state, %a:x.rdi, %b:x.rsi):\n    x.RET64\n    > ^exit %s\n  ^exit(%e:state):\n}\n";

struct Fixture {
    module: Module,
    block: BlockId,
    state: ValueId,
    a: ValueId,
    b: ValueId,
}

fn fixture() -> Fixture {
    let module = llparse::mir_parse::parse_file(BASE).unwrap();
    let function = &module.functions[0];
    let block = function.entry(&module.contexts[0]).unwrap();
    let arguments = module.contexts[0].block(block).arguments().to_vec();
    Fixture {
        block,
        state: arguments[0],
        a: arguments[1],
        b: arguments[2],
        module,
    }
}

impl Fixture {
    /// The function's text; it parses back to the same text and verifies.
    fn text(&self) -> String {
        let errors = self.module.verify();
        assert!(
            errors.is_empty(),
            "{errors:?}\n{}",
            llparse::mir_print::print_file(&self.module)
                .into_utf8()
                .unwrap()
        );
        let text = llparse::mir_print::print_file(&self.module)
            .into_utf8()
            .unwrap();
        let again = llparse::mir_parse::parse_file(&text).unwrap();
        assert_eq!(
            llparse::mir_print::print_file(&again).into_utf8().unwrap(),
            text
        );
        text
    }
}

fn body(text: &str) -> Vec<&str> {
    text.lines()
        .filter(|l| l.starts_with("    "))
        .map(str::trim)
        .collect()
}

#[test]
fn arithmetic_has_widened_constraints_and_implicit_results() {
    let mut f = fixture();
    let add = MachineBuilder::new(ADD32rr, f.block)
        .reg("src1", f.a)
        .reg("src2", f.b)
        .build(&mut f.module.contexts[0])
        .unwrap();
    assert_eq!(
        add.results().map(|(n, _)| n).collect::<Vec<_>>(),
        ["dst", "eflags"]
    );
    let context = &f.module.contexts[0];
    let Type::Class(dst) = &context.value(add.result("dst")).ty else {
        panic!()
    };
    assert_eq!(dst.class.name(), "GR64");
    assert_eq!(dst.subregister.map(|s| s.name()), Some("sub_32bit"));
    let text = f.text();
    let lines = body(&text);
    // Before the terminator.
    assert!(
        lines[0].contains("x.ADD32rr %") && lines[0].contains("x.gr64<sub_32bit>"),
        "{lines:?}"
    );
    assert_eq!(lines[1], "x.RET64");
    assert!(
        lines[0].starts_with("%") && lines[0].contains(":x.eflags"),
        "{lines:?}"
    );
}

#[test]
fn loads_take_state_and_address_registers() {
    let mut f = fixture();
    let load = MachineBuilder::new(MOV64rm, f.block)
        .state(f.state)
        .address("src", Address::base(f.a, 0).index(f.b, 3))
        .build(&mut f.module.contexts[0])
        .unwrap();
    assert!(load.state().is_some());
    let text = f.text();
    assert!(
        body(&text)[0].contains("x.MOV64rm [(#1,#2,8)] %s:state, %a:x.gr64, %b:x.gr64"),
        "{text}"
    );
}

#[test]
fn stores_immediates_and_offsets() {
    let mut f = fixture();
    MachineBuilder::new(MOV32mi, f.block)
        .state(f.state)
        .address("dst", Address::base(f.a, 8))
        .imm("src", -3)
        .build(&mut f.module.contexts[0])
        .unwrap();
    MachineBuilder::new(MOV64ri, f.block)
        .imm("src", 18446744073709551615)
        .build(&mut f.module.contexts[0])
        .unwrap();
    let text = f.text();
    let lines = body(&text);
    assert!(
        lines[0].contains("x.MOV32mi [8(#1), -3] %s:state, %a:x.gr64"),
        "{text}"
    );
    assert!(
        lines[1].contains("x.MOV64ri [18446744073709551615]"),
        "{text}"
    );
}

#[test]
fn conditions_symbols_and_frame_slots() {
    let mut f = fixture();
    let compare = MachineBuilder::new(CMP64rr, f.block)
        .reg("src1", f.a)
        .reg("src2", f.b)
        .build(&mut f.module.contexts[0])
        .unwrap();
    MachineBuilder::new(SETCCr, f.block)
        .reg("eflags", compare.result("eflags"))
        .cond("cond", CondCode::LESS)
        .build(&mut f.module.contexts[0])
        .unwrap();
    f.module.functions[0]
        .stack_objects
        .push(StackObject::new("slot", 8, 8));
    let slot = ConstantAddress {
        offset: 0,
        relocation: Relocation::StackAddress,
        target: AddressTarget::FrameSlot("slot".into()),
    };
    MachineBuilder::new(LEA64r, f.block)
        .address("src", Address::constant(slot))
        .frame_state(f.state)
        .build(&mut f.module.contexts[0])
        .unwrap();
    let symbol = ConstantAddress {
        offset: 4,
        relocation: Relocation::RipRel,
        target: AddressTarget::Symbol("table".into()),
    };
    MachineBuilder::new(LEA64r, f.block)
        .address("src", Address::constant(symbol))
        .build(&mut f.module.contexts[0])
        .unwrap();
    let text = f.text();
    assert!(text.contains("x.SETCCr [$x.less] %"), "{text}");
    assert!(text.contains("x.LEA64r [slot] %s:state"), "{text}");
    assert!(text.contains("x.LEA64r [@table@RIPREL +4]"), "{text}");
}

#[test]
fn placement_before_an_anchor() {
    let mut f = fixture();
    let first = MachineBuilder::new(MOV64rr, f.block)
        .reg("src", f.a)
        .build(&mut f.module.contexts[0])
        .unwrap();
    MachineBuilder::new(MOV64rr, f.block)
        .reg("src", f.b)
        .before(first.op)
        .build(&mut f.module.contexts[0])
        .unwrap();
    let text = f.text();
    let lines = body(&text);
    assert!(
        lines[0].contains("%b:x.gr64") && lines[1].contains("%a:x.gr64"),
        "{text}"
    );
}

#[test]
fn misuse_is_reported_and_builds_nothing() {
    let mut f = fixture();
    let before = f.module.contexts[0].block(f.block).operations().len();
    let context = &mut f.module.contexts[0];
    let mut error = |builder: MachineBuilder| builder.build(&mut *context).unwrap_err();
    let (a, b, state) = (f.a, f.b, f.state);
    assert!(
        error(MachineBuilder::new(ADD32rr, f.block).reg("src1", a))
            .contains("missing register operand 'src2'")
    );
    assert!(
        error(
            MachineBuilder::new(ADD32rr, f.block)
                .reg("src1", a)
                .reg("src2", b)
                .reg("src3", a)
        )
        .contains("no register operand 'src3'")
    );
    assert!(
        error(
            MachineBuilder::new(ADD32rr, f.block)
                .reg("src1", a)
                .reg("src2", b)
                .state(state)
        )
        .contains("takes no state")
    );
    assert!(
        error(MachineBuilder::new(MOV64rm, f.block).address("src", Address::base(a, 0)))
            .contains("missing the state operand")
    );
    assert!(error(MachineBuilder::new(MOV64ri, f.block)).contains("missing property 'src'"));
    assert!(
        error(MachineBuilder::new(MOV64ri, f.block).imm("nope", 1)).contains("no property 'nope'")
    );
    assert!(
        error(MachineBuilder::new(SETCCr, f.block).cond("cond", CondCode::LESS))
            .contains("missing register operand 'eflags'")
    );
    assert!(
        error(MachineBuilder::new(MOV64ri, f.block).cond("src", CondCode::LESS))
            .contains("cannot be")
    );
    assert_eq!(
        f.module.contexts[0].block(f.block).operations().len(),
        before,
        "nothing was made"
    );
}
