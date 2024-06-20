from __future__ import annotations

from dataclasses import dataclass

from .mlir import Block, Region


@dataclass(slots=True)
class MIFunction(Region):
    exit: Block | None = None

    def entry(self) -> Block:
        return self.blocks[0]
