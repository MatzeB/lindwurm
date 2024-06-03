from __future__ import annotations

from .tokens import Token, make_token

IDENTIFIERS: dict[str, Token] = {}


def _identifier(name: str) -> Token:
    token = make_token(name)
    IDENTIFIERS[name] = token
    return token


id_define = _identifier("define")

# Types {{{
id_float = _identifier("float")
id_double = _identifier("double")
id_void = _identifier("void")
id_ptr = _identifier("ptr")
# }}}

# Linkage specifiers {{{
id_private = _identifier("private")
id_internal = _identifier("internal")
id_weak = _identifier("weak")
id_weak_odr = _identifier("weak_odr")
id_linkonce = _identifier("linkonce")
id_linkonce_odr = _identifier("linkonce_odr")
id_available_externally = _identifier("available_externally")
id_appending = _identifier("appending")
id_common = _identifier("common")
id_extern_weak = _identifier("extern_weak")
id_external = _identifier("external")
# }}}

# Instructions {{{
id_ret = _identifier("ret")
# }}}
