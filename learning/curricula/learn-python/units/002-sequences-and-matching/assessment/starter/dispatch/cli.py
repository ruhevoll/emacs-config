"""Dispatch command-line boundary."""

import argparse
from pathlib import Path

from .queue import apply_commands
from .records import parse_commands
from .report import render_history, render_queue


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path)
    parser.add_argument("--history-limit", type=int, default=3)
    args = parser.parse_args(argv)
    with args.path.open(encoding="utf-8") as source:
        commands = parse_commands(source)
    queue, history = apply_commands(commands, args.history_limit)
    print(render_queue(queue))
    print(render_history(history))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
