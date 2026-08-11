"""Duplicate detection and stable reporting for imported records."""

from .normalize import normalize_key


def find_duplicates(records: list[tuple[str, str]]) -> dict[str, list[tuple[str, str]]]:
    """Group records by normalize_key(display_name); return only groups with 2+ entries."""
    raise NotImplementedError(
        "Group by normalize_key, keep only groups larger than one"
    )


def render_report(records: list[tuple[str, str]], duplicates: dict) -> str:
    """Render the stable report described in README.org."""
    raise NotImplementedError("Implement report rendering")
