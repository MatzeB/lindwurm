"""A load folded into a SIMD conversion makes an operation with the memory
form's operands: the address and state, as the register form has only its
source. An implicit register use there (MXCSR) is one the fold does not
build, and the function check after selection rejects it."""

from __future__ import annotations

from x86.isel._isel_simd import _CONVERT_MEMORY


def test_memory_forms_take_only_address_and_state() -> None:
    for register, memory in _CONVERT_MEMORY.items():
        assert [s for s in dir(register) if s.startswith("OP_")] == ["OP_src"]
        operands = sorted(s for s in dir(memory) if s.startswith("OP_"))
        assert operands == ["OP_src", "OP_state"], memory.name
