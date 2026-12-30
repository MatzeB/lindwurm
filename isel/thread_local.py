"""Choose the TLS access model for a global from linkage and module policy."""

from __future__ import annotations

from llvm_ir.globals import GlobalValue
from llvm_ir.thread_local import ThreadLocalMode


def tls_model(variable: GlobalValue, shared_library: bool) -> ThreadLocalMode:
    """The model to access `variable` with, as LLVM's
    TargetMachine::getTLSModel(): code for a shared library cannot know the
    offset of a variable from the thread pointer, only its offset in the
    module's block if the variable is in this module (`dso_local`); an
    executable can have the offset of its own variables as a constant and that
    of the others from the GOT. A model the IR asks for wins where it is
    more specific."""
    local = variable.dso_local
    if shared_library:
        model = (
            ThreadLocalMode.LOCAL_DYNAMIC if local else ThreadLocalMode.GENERAL_DYNAMIC
        )
    else:
        model = ThreadLocalMode.LOCAL_EXEC if local else ThreadLocalMode.INITIAL_EXEC
    declared = getattr(variable, "thread_local_mode", None)
    assert isinstance(declared, ThreadLocalMode)
    return declared if declared.value > model.value else model
