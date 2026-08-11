"""Command-line boundary for the scoreboard package."""

import argparse
from pathlib import Path

from .report import render_scoreboard
from .scoring import parse_rows


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=Path)
    args = parser.parse_args(argv)
    with args.path.open(encoding="utf-8") as source:
        records = parse_rows(source)
    print(render_scoreboard(records))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
