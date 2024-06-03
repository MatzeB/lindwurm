#!/bin/sh
ruff format "$@"
ruff check "$@"
mypy .
