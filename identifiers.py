from tokens import make_token

IDENTIFIERS = {}


def _identifier(name):
    token = make_token(name)
    IDENTIFIERS[name] = token
    return token


id_define = _identifier("define")
