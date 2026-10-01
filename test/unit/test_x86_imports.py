"""Public MIR readers must not partially initialize the instruction selector."""

from __future__ import annotations

import subprocess
import sys


def test_parser_before_codegen_in_a_fresh_interpreter() -> None:
    result = subprocess.run(
        [
            sys.executable,
            "-c",
            """
import sys
from io import StringIO
from x86.parse import parse_mir
assert 'x86.isel' not in sys.modules
from x86 import isel
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
assert isel._isel_value_now.__globals__ is vars(isel)
module = parse(StringIO('''
define double @f(double %x, double %y) {
    %a = fpext double %x to x86_fp80
    %b = fpext double %y to x86_fp80
    %sum = fadd x86_fp80 %a, %b
    %result = fptrunc x86_fp80 %sum to double
    ret double %result
}
'''))
assert module is not None
source = module.functions[0]
function = lower_to_x86(source, x86_policy(source))
context = MIVerifyContext()
check_function(context, function)
assert not context.errors, context.errors
""",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr
