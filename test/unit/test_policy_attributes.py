"""check_attributes() accepts attributes without effect on code and refuses
those that ask for code we do not generate."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_parse.parser import parse
from x86.policy import UnsupportedAttributeError, check_attributes

SOURCE = """
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define noalias ptr @alloc(i64 %n) #0 {
  ret ptr null
}

define void @guarded() #1 {
  ret void
}

attributes #0 = { nounwind allocsize(0) }
attributes #1 = { nounwind sspstrong }
"""


def test_allocsize_has_no_effect() -> None:
    module = parse(StringIO(SOURCE))
    check_attributes(next(f for f in module.functions if f.name == "alloc"))


def test_stack_protector_refused() -> None:
    module = parse(StringIO(SOURCE))
    with pytest.raises(UnsupportedAttributeError, match="sspstrong"):
        check_attributes(next(f for f in module.functions if f.name == "guarded"))
