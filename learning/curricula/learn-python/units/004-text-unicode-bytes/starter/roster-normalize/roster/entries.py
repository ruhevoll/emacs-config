"""Parse and deduplicate dirty, multilingual signup rows."""

from collections.abc import Iterable

from .normalize import normalize_key


def parse_rows(rows: Iterable[str]) -> list[tuple[str, str]]:
    """Parse nonblank 'name,email' rows into (name, email) pairs.

    Leading/trailing whitespace around each field is stripped, but a name's
    own characters are otherwise left exactly as entered. Blank rows are
    skipped.
    """
    raise NotImplementedError("Split each nonblank row on the first comma")


def dedupe(entries: list[tuple[str, str]]) -> list[tuple[str, str]]:
    """Return *entries* with duplicates removed, keeping the first occurrence.

    Two entries are duplicates when their names produce the same
    normalize_key, regardless of case, whitespace, or NFC/NFD spelling. The
    kept entry's name is left exactly as first entered.
    """
    raise NotImplementedError("Keep the first entry seen for each normalized key")
