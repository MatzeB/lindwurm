"""Input a backend refuses on purpose.

A target raises a `RefusedInputError` for what the input asks of it that it
does not do, as llc refuses it: inline assembly that needs more registers
than there are, or a function attribute it does not generate code for. The
drivers report it as an error of the input, by its message, rather than as
a failure of the compiler, and need not know the target's classes.
"""

from __future__ import annotations


class RefusedInputError(Exception):
    """Input the target refuses; the message says what and where."""
