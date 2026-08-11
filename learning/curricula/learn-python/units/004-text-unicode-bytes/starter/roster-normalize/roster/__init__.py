"""Signup roster ingestion and deduplication for Unit 4."""

from .entries import dedupe, parse_rows
from .normalize import normalize_key

__all__ = ["dedupe", "normalize_key", "parse_rows"]
