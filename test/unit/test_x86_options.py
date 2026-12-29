"""x86/options.py spells the backend's choices as plain values, so that the
command line parses without loading the backend; they must agree."""

from __future__ import annotations

import argparse

import x86.options as x86_options
from isel.memory_disambiguate import DISAMBIGUATION_CHOICES
from regalloc.context import REGALLOC_EXPERIMENTS
from scheduler.block_layout import LayoutTies
from x86.passes import PLACE_FOLDS, X86PipelineOptions


def test_plain_choices_agree_with_the_backend() -> None:
    assert tuple(sorted(REGALLOC_EXPERIMENTS)) == x86_options.REGALLOC_EXPERIMENTS
    assert tuple(DISAMBIGUATION_CHOICES) == x86_options.DISAMBIGUATION_CHOICES
    assert tuple(ties.value for ties in LayoutTies) == x86_options.LAYOUT_TIES
    assert PLACE_FOLDS == x86_options.PLACE_FOLDS


def test_defaults_agree_with_the_pipeline_options() -> None:
    parser = argparse.ArgumentParser()
    x86_options.add_options(parser)
    x86_options.add_more_options(parser)
    args = parser.parse_args([])
    defaults = X86PipelineOptions()
    assert args.layout_ties == defaults.layout_ties.value
    assert args.scheduler == defaults.scheduler
