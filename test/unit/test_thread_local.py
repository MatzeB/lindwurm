from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel.llvm2mir import llvm2mir
from llvm_ir.globals import GlobalVariable
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat
from llvm_ir.thread_local import ThreadLocalMode
from llvm_parse.parser import parse
from x86.isel.thread_local import tls_model
from x86.policy import x86_policy

GD = ThreadLocalMode.GENERAL_DYNAMIC
LD = ThreadLocalMode.LOCAL_DYNAMIC
IE = ThreadLocalMode.INITIAL_EXEC
LE = ThreadLocalMode.LOCAL_EXEC

_FLAGS = {
    "": "",
    "pic": '!llvm.module.flags = !{!0}\n!0 = !{i32 8, !"PIC Level", i32 2}\n',
    "pie": (
        "!llvm.module.flags = !{!0, !1}\n"
        '!0 = !{i32 8, !"PIC Level", i32 2}\n'
        '!1 = !{i32 7, !"PIE Level", i32 2}\n'
    ),
    "no-plt": (
        "!llvm.module.flags = !{!0, !1}\n"
        '!0 = !{i32 8, !"PIC Level", i32 2}\n'
        '!1 = !{i32 7, !"RtLibUseGOT", i32 1}\n'
    ),
}


def _module(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _variable(module: Module, name: str) -> GlobalVariable:
    variable = module.symbols[name]
    assert isinstance(variable, GlobalVariable)
    return variable


@pytest.mark.parametrize(
    ("declaration", "shared_library", "model"),
    [
        # As LLVM's TargetMachine::getTLSModel().
        ("external thread_local global i32", True, GD),
        ("internal thread_local global i32 0", True, LD),
        ("dso_local thread_local global i32 0", True, LD),
        ("hidden thread_local global i32 0", True, LD),
        ("external thread_local global i32", False, IE),
        ("thread_local global i32 0", False, IE),
        ("dso_local thread_local global i32 0", False, LE),
        # A declared model wins where it is more specific.
        ("external thread_local(initialexec) global i32", True, IE),
        ("internal thread_local(localexec) global i32 0", True, LE),
        ("external thread_local(localdynamic) global i32", True, LD),
        ("dso_local thread_local(localdynamic) global i32 0", False, LE),
    ],
)
def test_tls_model(
    declaration: str, shared_library: bool, model: ThreadLocalMode
) -> None:
    module = _module(f"@v = {declaration}\n")
    assert tls_model(_variable(module, "v"), shared_library) is model


@pytest.mark.parametrize(
    ("flags", "shared_library"), [("", False), ("pic", True), ("pie", False)]
)
def test_shared_library_from_module_flags(flags: str, shared_library: bool) -> None:
    module = _module(f"define void @f() {{\n  ret void\n}}\n{_FLAGS[flags]}")
    assert x86_policy(module.functions[0]).shared_library is shared_library


@pytest.mark.parametrize(("flags", "got"), [("pic", False), ("no-plt", True)])
def test_rtlib_use_got_from_module_flags(flags: str, got: bool) -> None:
    module = _module(f"define void @f() {{\n  ret void\n}}\n{_FLAGS[flags]}")
    assert x86_policy(module.functions[0]).rtlib_use_got is got


@pytest.mark.parametrize(
    ("triple", "segment", "descriptors", "object_format"),
    [
        ("", True, False, ObjectFormat.ELF),
        ("x86_64-unknown-linux-gnu", True, False, ObjectFormat.ELF),
        ("x86_64-linux-android", True, False, ObjectFormat.ELF),
        ("x86_64-unknown-linux-musl", False, False, ObjectFormat.ELF),
        ("x86_64-unknown-freebsd14.0", False, False, ObjectFormat.ELF),
        ("x86_64-unknown-fuchsia", True, True, ObjectFormat.ELF),
        ("x86_64-apple-macosx11.0.0", False, False, ObjectFormat.MACHO),
    ],
)
def test_policy_from_triple(
    triple: str, segment: bool, descriptors: bool, object_format: ObjectFormat
) -> None:
    module = _module(
        f'target triple = "{triple}"\ndefine void @f() {{\n  ret void\n}}\n'
    )
    policy = x86_policy(module.functions[0])
    assert policy.thread_pointer_segment is segment
    assert policy.tls_descriptors is descriptors
    assert policy.object_format is object_format


def test_threadlocal_address_is_the_variable() -> None:
    module = _module(
        """
        @v = thread_local global i32 0
        declare ptr @llvm.threadlocal.address.p0(ptr)
        define ptr @f() {
          %p = call ptr @llvm.threadlocal.address.p0(ptr @v)
          ret ptr %p
        }
        """
    )
    function = llvm2mir(module.functions[1])
    names = [operation.name for block in function for operation in block]
    assert ops.I_Call not in names
    assert names.count(ops.I_ThreadLocal) == 1
    assert ops.I_Global not in names


def test_threadlocal_address_needs_a_thread_local() -> None:
    module = _module(
        """
        @v = global i32 0
        declare ptr @llvm.threadlocal.address.p0(ptr)
        define ptr @f() {
          %p = call ptr @llvm.threadlocal.address.p0(ptr @v)
          ret ptr %p
        }
        """
    )
    with pytest.raises(ValueError, match="thread-local"):
        llvm2mir(module.functions[1])
