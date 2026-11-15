"""Reject raw object addresses as identity keys; allow reviewed id-ok comments.

Python's symbol tables distinguish builtin id from shadowed names. Check both
calls and references (including key=id and assigning aliases), imports of id,
and qualified access through imported builtins aliases. Comments and strings
are not code. An exception must say ``# id-ok: reason`` on the use's line or
on the immediately preceding comment line, and the reason explains what
retains the objects or why the address is only diagnostic output. This is an
accidental-use guard,
not an attempt to prevent deliberately dynamic access through eval/getattr.
"""

from __future__ import annotations

import ast
import io
import re
import symtable
import sys
import tokenize
from collections import defaultdict, deque
from pathlib import Path

_EXCLUDED = {
    ".git",
    ".venv",
    "build",
    "gen",
    "__pycache__",
    ".ruff_cache",
    ".pytest_cache",
}


def _tables(root: symtable.SymbolTable) -> list[symtable.SymbolTable]:
    result = [root]
    for table in root.get_children():
        result.extend(_tables(table))
    return result


def _binds_id(nodes: list[ast.AST]) -> bool:
    """Bindings in one scope, excluding inlined comprehension locals."""
    pending = list(nodes)
    while pending:
        node = pending.pop()
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            if node.name == "id":
                return True
            continue
        if isinstance(
            node,
            (ast.Lambda, ast.ListComp, ast.SetComp, ast.DictComp, ast.GeneratorExp),
        ):
            continue
        if (
            isinstance(node, ast.Name)
            and node.id == "id"
            and isinstance(node.ctx, ast.Store)
        ):
            return True
        if isinstance(node, ast.arg) and node.arg == "id":
            return True
        if isinstance(node, (ast.Import, ast.ImportFrom)) and any(
            (alias.asname or alias.name.split(".")[0]) == "id" for alias in node.names
        ):
            return True
        pending.extend(ast.iter_child_nodes(node))
    return False


class _Uses(ast.NodeVisitor):
    def __init__(self, root: symtable.SymbolTable, tree: ast.Module) -> None:
        self.scopes = [root]
        self.binds_id = {root: _binds_id(list(tree.body))}
        self.comprehension_id = False
        self.tables: dict[tuple[str, int], deque[symtable.SymbolTable]] = defaultdict(
            deque
        )
        for table in _tables(root)[1:]:
            # Generic definitions also have a same-named type-parameter table;
            # their executable body belongs to the function/class table.
            if table.get_type() in ("function", "class"):
                self.tables[table.get_name(), table.get_lineno()].append(table)
        self.imports: set[tuple[symtable.SymbolTable, str]] = set()
        self.uses: list[
            tuple[ast.Name | ast.Attribute, tuple[symtable.SymbolTable, ...]]
        ] = []
        self.lines: set[int] = set()

    def _body(
        self, node: ast.stmt | ast.expr, name: str, body: list[ast.stmt] | ast.expr
    ) -> None:
        self.scopes.append(self.tables[name, node.lineno].popleft())
        nodes: list[ast.AST] = list(body) if isinstance(body, list) else [body]
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)):
            nodes.append(node.args)
        self.binds_id[self.scopes[-1]] = _binds_id(nodes)
        if isinstance(body, list):
            for statement in body:
                self.visit(statement)
        else:
            self.visit(body)
        self.scopes.pop()

    def visit_FunctionDef(self, node: ast.FunctionDef | ast.AsyncFunctionDef) -> None:
        self.visit(node.args)
        for decorator in node.decorator_list:
            self.visit(decorator)
        if node.returns is not None:
            self.visit(node.returns)
        self._body(node, node.name, node.body)

    def visit_AsyncFunctionDef(self, node: ast.AsyncFunctionDef) -> None:
        self.visit_FunctionDef(node)

    def visit_ClassDef(self, node: ast.ClassDef) -> None:
        for expression in [*node.bases, *node.keywords, *node.decorator_list]:
            self.visit(expression)
        self._body(node, node.name, node.body)

    def visit_Lambda(self, node: ast.Lambda) -> None:
        self.visit(node.args)
        self._body(node, "lambda", node.body)

    def _comprehension(
        self,
        node: ast.ListComp | ast.SetComp | ast.DictComp | ast.GeneratorExp,
        name: str,
    ) -> None:
        self.visit(node.generators[0].iter)
        tables = self.tables[name, node.lineno]
        # Python 3.12+ inlines list/set/dict comprehensions in the parent scope.
        self.scopes.append(tables.popleft() if tables else self.scopes[-1])
        outer_id = self.comprehension_id
        self.comprehension_id |= any(
            isinstance(target, ast.Name) and target.id == "id"
            for generator in node.generators
            for target in ast.walk(generator.target)
        )
        for index, generator in enumerate(node.generators):
            if index:
                self.visit(generator.iter)
            self.visit(generator.target)
            for condition in generator.ifs:
                self.visit(condition)
        if isinstance(node, ast.DictComp):
            self.visit(node.key)
            self.visit(node.value)
        else:
            self.visit(node.elt)
        self.scopes.pop()
        self.comprehension_id = outer_id

    def visit_ListComp(self, node: ast.ListComp) -> None:
        self._comprehension(node, "listcomp")

    def visit_SetComp(self, node: ast.SetComp) -> None:
        self._comprehension(node, "setcomp")

    def visit_DictComp(self, node: ast.DictComp) -> None:
        self._comprehension(node, "dictcomp")

    def visit_GeneratorExp(self, node: ast.GeneratorExp) -> None:
        self._comprehension(node, "genexpr")

    def visit_Import(self, node: ast.Import) -> None:
        for alias in node.names:
            if alias.name == "builtins":
                self.imports.add((self.scopes[-1], alias.asname or alias.name))

    def visit_ImportFrom(self, node: ast.ImportFrom) -> None:
        if (
            node.level == 0
            and node.module == "builtins"
            and any(alias.name in ("id", "*") for alias in node.names)
        ):
            self.lines.add(node.lineno)

    def visit_Name(self, node: ast.Name) -> None:
        if (
            node.id == "id"
            and isinstance(node.ctx, ast.Load)
            and not self.comprehension_id
        ):
            self.uses.append((node, tuple(self.scopes)))

    def visit_Attribute(self, node: ast.Attribute) -> None:
        if node.attr == "id" and isinstance(node.value, ast.Name):
            self.uses.append((node, tuple(self.scopes)))
        self.generic_visit(node)

    def resolve(self) -> set[int]:
        for node, scopes in self.uses:
            if isinstance(node, ast.Name):
                name = node.id
            else:
                assert isinstance(node.value, ast.Name)
                name = node.value.id
            symbol = (
                scopes[-1].lookup(name)
                if name in scopes[-1].get_identifiers()
                else None
            )
            if symbol is None or symbol.is_global():
                scope = scopes[0]
            elif symbol.is_free():
                scope = next(
                    outer
                    for outer in reversed(scopes[:-1])
                    if outer.get_type() != "class"
                    and name in outer.get_identifiers()
                    and outer.lookup(name).is_local()
                )
            else:
                scope = scopes[-1]
            if isinstance(node, ast.Name):
                # Inlined comprehension targets must not hide builtin uses
                # outside the comprehension itself.
                candidates = (
                    scopes[:1] if symbol is None or symbol.is_global() else scopes
                )
                if not any(
                    self.binds_id.get(candidate, False)
                    for candidate in candidates
                    if candidate is scopes[-1] or candidate.get_type() != "class"
                ):
                    self.lines.add(node.lineno)
            elif (scope, name) in self.imports:
                self.lines.add(node.lineno)
        return self.lines


def violations(source: str, filename: str = "<string>") -> list[int]:
    """Line numbers of raw identity uses without an explicit rationale."""
    tree = ast.parse(source, filename)
    uses = _Uses(symtable.symtable(source, filename, "exec"), tree)
    uses.visit(tree)
    comments = {
        token.start[0]
        for token in tokenize.generate_tokens(io.StringIO(source).readline)
        if token.type == tokenize.COMMENT and re.search(r"\bid-ok:\s*\S", token.string)
    }
    lines = source.splitlines()
    return sorted(
        line
        for line in uses.resolve()
        if line not in comments
        and not (line - 1 in comments and lines[line - 2].lstrip().startswith("#"))
    )


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    failed = False
    for directory, subdirs, filenames in root.walk():
        subdirs[:] = sorted(name for name in subdirs if name not in _EXCLUDED)
        for name in sorted(filenames):
            if not name.endswith(".py"):
                continue
            path = directory / name
            for line in violations(path.read_text(encoding="utf-8"), str(path)):
                print(
                    f"{path.relative_to(root)}:{line}: "
                    "use object keys or identity_key(); "
                    "raw id requires '# id-ok: reason'"
                )
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
