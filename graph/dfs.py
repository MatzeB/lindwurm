from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator


def pre_and_postorder[NodeT](
    roots: Iterable[NodeT],
    successors: Callable[[NodeT], Iterable[NodeT]],
) -> tuple[list[NodeT], list[NodeT]]:
    """Return DFS preorder and postorder without using the Python call stack.

    Visit each reachable, hashable node once, following root and successor
    iteration order. Roots may have predecessors and may overlap in reachability.
    """
    preorder: list[NodeT] = []
    postorder: list[NodeT] = []
    seen: set[NodeT] = set()
    stack: list[tuple[NodeT, Iterator[NodeT]]] = []
    for root in roots:
        if root in seen:
            continue
        seen.add(root)
        preorder.append(root)
        stack.append((root, iter(successors(root))))
        while stack:
            node, iterator = stack[-1]
            for succ in iterator:
                if succ not in seen:
                    seen.add(succ)
                    preorder.append(succ)
                    stack.append((succ, iter(successors(succ))))
                    break
            else:
                postorder.append(node)
                stack.pop()
    return preorder, postorder


def postorder[NodeT](
    roots: Iterable[NodeT], successors: Callable[[NodeT], Iterable[NodeT]]
) -> list[NodeT]:
    """Return DFS postorder for the graph reachable from roots."""
    order: list[NodeT] = []
    seen: set[NodeT] = set()
    stack: list[tuple[NodeT, Iterator[NodeT]]] = []
    for root in roots:
        if root in seen:
            continue
        seen.add(root)
        stack.append((root, iter(successors(root))))
        while stack:
            node, iterator = stack[-1]
            for succ in iterator:
                if succ not in seen:
                    seen.add(succ)
                    stack.append((succ, iter(successors(succ))))
                    break
            else:
                order.append(node)
                stack.pop()
    return order
