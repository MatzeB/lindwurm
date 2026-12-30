"""Reparsing a function leaves its siblings and the module footer alone."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

PROGRAM = """target triple = "ARCH-unknown-linux-gnu"
$first = comdat any
@number = global i32 42
@alias = alias i32, ptr @number
@address = global ptr blockaddress(@second, %taken)
declare i32 @__gxx_personality_v0(...)
declare void @other()

define linkonce_odr i32 @first() comdat !section_prefix !0 {
  %x = load i32, ptr @alias
  ret i32 %x
}

define void @second(i1 %cond) uwtable personality ptr @__gxx_personality_v0 {
  br i1 %cond, label %taken, label %done
taken:
  invoke void @other() to label %done unwind label %cleanup
cleanup:
  %p = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %p
done:
  ret void
}

!0 = !{!"function_section_prefix", !"startup"}
!llvm.module.flags = !{!1}
!1 = !{i32 1, !"wchar_size", i32 4}
"""


@pytest.mark.parametrize("arch", ["aarch64", "x86_64"])
def test_reparse_module(tmp_path: Path, arch: str) -> None:
    source = tmp_path / "multiple.ll"
    source.write_text(PROGRAM.replace("ARCH", arch))
    capture = source.with_suffix(".mi")
    driver = [sys.executable, "cg_test.py"]
    capture.write_bytes(
        subprocess.check_output([*driver, "--stop-after=llvm2mir", str(source)])
    )
    for path, options in ((source, []), (capture, ["--start-after=llvm2mir"])):
        command = [*driver, *options, "--asm=full", "-function-sections", str(path)]
        assembly = subprocess.check_output(command, text=True)
        assert assembly.index("\nfirst:") < assembly.index("\nsecond:")
        assert assembly.count("\nnumber:") == 1
        assert "alias" in assembly
        assert (
            subprocess.check_output([*command, "--reparse-after=all"], text=True)
            == assembly
        )
