"""The repository's tests, a regular package so that `test.mir.fixtures` and
the like import from here: a namespace package would lose to the standard
library's own `test` package, which some Python builds, Nix's among them,
install."""
