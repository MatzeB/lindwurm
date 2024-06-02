from tokens import make_token

INSTRUCTIONS = {}


def _instruction(name: str):
    token = make_token(name)
    INSTRUCTIONS[name] = token
    return token


insn_ret = _instruction("ret")
