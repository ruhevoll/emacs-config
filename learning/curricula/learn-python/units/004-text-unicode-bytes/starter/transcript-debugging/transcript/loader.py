"""Load and preview transcript files. Contains planted defects to repair."""

from pathlib import Path


def read_transcript(path: Path) -> str:
    """Read the full transcript text from *path*."""
    # BUG: hardcodes an encoding that cannot represent this project's actual
    # UTF-8 transcript files, so any non-ASCII content fails to decode.
    with open(path, encoding="ascii") as source:
        return source.read()


def read_preview(path: Path, byte_limit: int) -> str:
    """Return a preview of at most byte_limit encoded bytes, as text."""
    data = Path(path).read_bytes()[:byte_limit]
    # BUG: decodes a byte-limited slice strictly, so a multi-byte character
    # straddling byte_limit raises instead of being safely dropped.
    return data.decode("utf-8")
