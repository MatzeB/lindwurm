from __future__ import annotations

from graph.dfs import postorder, pre_and_postorder


def test_dfs_orders_with_cycles_and_overlapping_roots() -> None:
    graph = {"a": ("b", "c"), "b": ("c",), "c": ("a",), "d": ()}
    roots = ("a", "b", "d", "a")
    preorder, finish_order = pre_and_postorder(iter(roots), graph.__getitem__)
    assert preorder == ["a", "b", "c", "d"]
    assert finish_order == ["c", "b", "a", "d"]
    assert postorder(roots, graph.__getitem__) == finish_order


def test_none_is_a_valid_node() -> None:
    graph: dict[str | None, tuple[str | None, ...]] = {None: ("exit",), "exit": ()}
    assert pre_and_postorder((None,), graph.__getitem__) == (
        [None, "exit"],
        ["exit", None],
    )
    assert postorder((None,), graph.__getitem__) == ["exit", None]
