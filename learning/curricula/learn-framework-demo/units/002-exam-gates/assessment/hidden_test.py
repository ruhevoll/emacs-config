"""Evaluator asset: deliberately not copied into the exam workspace."""

import importlib
import pathlib
import sys

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))
gate = importlib.import_module("gate")

assert gate.may_advance(True) is True
assert gate.may_advance(False) is False
print("hidden gate checks passed")
