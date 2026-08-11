"""Normalize signup names for deduplication without altering display text."""

import unicodedata


def normalize_key(name: str) -> str:
    """Return a whitespace-, case-, and normalization-insensitive key for *name*."""
    raise NotImplementedError("Strip whitespace, NFC-normalize, then casefold")
