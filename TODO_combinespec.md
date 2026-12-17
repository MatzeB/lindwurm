# TODO: combinespec

Open work in combinespec, the repository with the specified and proved
rewrite rules (`~/dev/combinespec`, remote `server:~/repos/combinespec.git`).
It is paused since 2026-12-16 in favor of other work. States are from that
day; check them before acting.

## To integrate

- [ ] Local `main` (33fd76d) is 6 commits ahead of `origin/main`, all of
  2026-11-29: local integer multiplication, division and remainder rules,
  unary negation in the patterns, full match patterns in the division
  tables. Review and push.
- [ ] Branch `claude_2_aligned_base` (199f25c), one commit on local `main`,
  not pushed; its tests, ruff, ty and coverage passed. It belongs to the
  rules of lindwurm 9c157d995 and b69630965:
  - `combine.ptradd.aligned-base`, new: rounding a pointer down with one
    mask (`R_ALIGNED_POINTER`), with `doc/backend/aligned_pointers.md`.
  - `combine.sub.mask`: pairs with a constant mask (`R_MASKED_SUBTRACTION`).
  - `combine.shift.scaled-field-mask`: a narrowed GEP index, and the
    corrected paragraph on x86 tuning for fast scalar shift masks.
- [ ] Branch `lean_proofs` has 6 commits that are not on `main`, the last of
  2026-11-04. Decide whether they are still wanted.

## To specify

- [ ] Loads narrowed to the bits that are read through block arguments and
  selects (lindwurm branch `claude_2_demanded_load`, LLVM's
  `CodeGenPrepare::optimizeLoadExt`). combinespec does not list the rule.
- [ ] After these, run `simplify_test.py --combinespec` against the new
  examples and record rules that lindwurm does not implement or implements
  differently.

## To tidy

- [ ] Untracked files in the main checkout: `a0.md`, `asu.md`, `x.ll`,
  `x.rules`. Keep or delete.
- [ ] The `codex/*` branches have no commits that are missing on `main`;
  most still have a worktree (`~/dev/combinespec_lean_*`,
  `~/dev/combinespec_shared_vectors`). Remove them once nobody needs them.
