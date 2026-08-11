"""Text/binary import tool for the Unit 4 practical examination."""

from .normalize import CONFUSABLES, normalize_key
from .records import decode_body, import_file, parse_header, parse_records
from .report import find_duplicates, render_report

__all__ = [
    "CONFUSABLES",
    "decode_body",
    "find_duplicates",
    "import_file",
    "normalize_key",
    "parse_header",
    "parse_records",
    "render_report",
]
