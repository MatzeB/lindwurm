from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator
from typing import TypeVar

NodeT = TypeVar("NodeT")


def postorder(
    roots: Iterable[NodeT], childs: Callable[[NodeT], Iterable[NodeT]]
) -> list[NodeT]:
    result: list[NodeT] = []
    seen: set[NodeT] = set()
    stack: list[NodeT] = []
    iterator = iter(roots)
    iterators: list[Iterator[NodeT]] = [iterator]

    while iterators:
        top_iterator = iterators[-1]

        while True:
            node = next(top_iterator, None)
            if node is None:
                if stack:
                    top = stack.pop()
                    result.append(top)
                iterators.pop()
                break
            if node not in seen:
                seen.add(node)
                stack.append(node)
                iterator = iter(childs(node))
                iterators.append(iterator)
                break
    return result
