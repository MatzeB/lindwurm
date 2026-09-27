"""Minimum-cost whole-register matching for two-phase assignment.

The rectangular Hungarian algorithm minimizes explicit move/preference costs.
Registers with identical units share a column; partial register packing is not
supported. Missing edges are forbidden. Runtime is O(P^2 R), space O(P R).
"""

from __future__ import annotations

from collections.abc import Hashable
from math import inf

from target.registers import Register

type Costs = dict[Hashable, dict[Register, float]]


def minimum_cost_match(
    choices: dict[Hashable, tuple[Register, ...]], costs: Costs
) -> dict[Hashable, Register] | None:
    keys = list(choices)
    units = list(dict.fromkeys(r.register_units for rs in choices.values() for r in rs))
    if len(keys) > len(units):
        return None
    columns = {unit: i for i, unit in enumerate(units)}
    matrix = [[inf] * len(units) for _ in keys]
    registers: dict[tuple[int, int], Register] = {}
    for i, key in enumerate(keys):
        for register in choices[key]:
            j = columns[register.register_units]
            cost = costs.get(key, {}).get(register, 0.0)
            if cost < matrix[i][j]:
                matrix[i][j] = cost
                registers[i, j] = register
    # p[j] is the row currently owning column j; column zero is the root.
    u = [0.0] * (len(keys) + 1)
    v = [0.0] * (len(units) + 1)
    p = [0] * (len(units) + 1)
    way = [0] * (len(units) + 1)
    for row in range(1, len(keys) + 1):
        p[0] = row
        column = 0
        distance = [inf] * (len(units) + 1)
        seen = [False] * (len(units) + 1)
        while True:
            seen[column] = True
            owner = p[column]
            delta, next_column = inf, 0
            for j in range(1, len(units) + 1):
                if seen[j]:
                    continue
                reduced = matrix[owner - 1][j - 1] - u[owner] - v[j]
                if reduced < distance[j]:
                    distance[j], way[j] = reduced, column
                if distance[j] < delta:
                    delta, next_column = distance[j], j
            if delta == inf:
                return None
            for j in range(len(units) + 1):
                if seen[j]:
                    u[p[j]] += delta
                    v[j] -= delta
                else:
                    distance[j] -= delta
            column = next_column
            if p[column] == 0:
                break
        while column:
            previous = way[column]
            p[column] = p[previous]
            column = previous
    return {
        keys[p[j] - 1]: registers[p[j] - 1, j - 1]
        for j in range(1, len(units) + 1)
        if p[j]
    }
