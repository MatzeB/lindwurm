from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass


@dataclass(slots=True)
class _Info[NodeT]:
    node: NodeT
    semi_dominator: _Info[NodeT]
    parent: _Info[NodeT] | None
    label: _Info[NodeT]
    ancestor: _Info[NodeT] | None
    dominator: _Info[NodeT] | None
    bucket: _Info[NodeT] | None

    pre_num: int

    def __init__(self, node: NodeT, parent: _Info[NodeT] | None, pre_num: int) -> None:
        self.node = node
        self.semi_dominator = self
        self.parent = parent
        self.label = self
        self.ancestor = None
        self.dominator = None
        self.bucket = None
        self.pre_num = pre_num


def _dom_compress[NodeT](info: _Info[NodeT]) -> None:
    ancestor = info.ancestor
    assert ancestor is not None
    ancestor_ancestor = ancestor.ancestor
    if ancestor_ancestor is not None:
        # TODO: non-recursive algorithm
        _dom_compress(ancestor)
        if ancestor.label.pre_num < info.label.pre_num:
            info.label = ancestor.label
        info.ancestor = ancestor_ancestor


def _dom_eval[NodeT](info: _Info[NodeT]) -> _Info[NodeT]:
    if info.ancestor is None:
        return info
    _dom_compress(info)
    return info.label


def compute_dominance[NodeT](
    entry: NodeT,
    predecessors: Callable[[NodeT], Iterable[NodeT]],
    successors: Callable[[NodeT], Iterable[NodeT]],
) -> None:
    """
    Compute dominance dominance relationship for a given flow graph.
    """
    info_list: list[_Info[NodeT]] = []
    infos: dict[NodeT, _Info[NodeT]] = {}
    info = _Info(entry, parent=None, pre_num=len(info_list))
    info_list.append(info)
    infos[entry] = info

    worklist: list[_Info[NodeT]] = [info]
    visited: set[NodeT] = {entry}

    # Step1: Initialize dfs-walk parent links
    while worklist:
        info = worklist.pop()
        node = info.node

        for succ in reversed(list(successors(node))):
            if succ in visited:
                continue
            visited.add(succ)
            # pre_num = len(visited)
            info = _Info(succ, parent=info, pre_num=len(info_list))
            info_list.append(info)
            infos[succ] = info
            worklist.append(info)

    for info in reversed(info_list):
        parent = info.parent
        if parent is None:
            continue
        node = info.node
        semi_dominator = info.semi_dominator
        # Step2: initialize semi dominators/compress
        for parent_node in predecessors(node):
            parent_info = infos.get(parent_node)
            if parent_info is None:
                # unreachable block
                continue
            label = _dom_eval(parent_info)
            label_semi_dominator = label.semi_dominator
            if label_semi_dominator.pre_num < semi_dominator.pre_num:
                semi_dominator = label_semi_dominator
                info.semi_dominator = semi_dominator

        # Add semi_dominator to bucket (linked list).
        info.bucket = semi_dominator.bucket
        semi_dominator.bucket = info

        info.ancestor = parent

        # Step3: Finalize dominator
        parent_bucket = parent.bucket
        while (parent_bucket := parent.bucket) is not None:
            parent.bucket = parent_bucket.bucket
            parent_bucket.bucket = None

            label = _dom_eval(parent_bucket)
            if label.semi_dominator.pre_num < parent_bucket.semi_dominator.pre_num:
                parent_bucket.dominator = label
            else:
                parent_bucket.dominator = info.parent

    # Step 4: Finalize
    for info in info_list:
        dominator = info.dominator
        if dominator is None:
            # control dead...
            continue

        if dominator is not info.semi_dominator:
            dominator = dominator.dominator
            assert dominator is not None
            info.dominator = dominator

        print(f"{dominator.node} directly dominates {info.node}")
