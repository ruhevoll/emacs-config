"""Parse a small header-prefixed, UTF-8 text import format."""

MAGIC = b"IN"


def parse_header(data: bytes) -> int:
    """Parse the 4-byte header (2-byte magic + big-endian uint16 count).

    Returns the declared record count. Raises ValueError if the header is
    too short or the magic bytes do not match MAGIC.
    """
    raise NotImplementedError("Validate MAGIC and unpack the big-endian count")


def decode_body(data: bytes) -> str:
    """Decode the body bytes as UTF-8, stripping a leading BOM if present."""
    raise NotImplementedError("Strip a UTF-8 BOM if present, then decode as UTF-8")


def parse_records(text: str) -> list[tuple[str, str]]:
    """Parse nonblank 'id,display_name' lines into (id, display_name) pairs.

    Raises ValueError containing the 1-based line number for a malformed
    line (wrong shape, or an empty id or display_name).
    """
    raise NotImplementedError("Parse each nonblank line as 'id,display_name'")


def import_file(path) -> list[tuple[str, str]]:
    """Read, validate, and parse an import file at *path*.

    Raises ValueError if the header's declared record count does not match
    the number of records actually found in the body.
    """
    raise NotImplementedError(
        "Read bytes, parse the header, decode the body, parse records, "
        "and check the declared count against the actual count"
    )
