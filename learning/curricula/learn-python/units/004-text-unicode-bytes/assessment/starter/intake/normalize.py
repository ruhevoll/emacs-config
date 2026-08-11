"""Normalize display names into a canonical lookup/dedup key."""

import unicodedata

# Two Cyrillic/Latin homoglyph pairs that are visually indistinguishable in
# most fonts and both plausible in an ordinary display name; kept as an
# explicit, small, self-contained table rather than a general confusables
# database. Keys are lowercase because normalize_key applies this table
# after casefolding.
CONFUSABLES = {
    "а": "a",  # CYRILLIC SMALL LETTER A looks identical to LATIN SMALL LETTER A
    "е": "e",  # CYRILLIC SMALL LETTER IE looks identical to LATIN SMALL LETTER E
}


def normalize_key(name: str) -> str:
    """Return a canonical lookup key: NFC-normalize, casefold, then delatinize."""
    raise NotImplementedError(
        "NFC-normalize, casefold, then substitute CONFUSABLES characters"
    )
