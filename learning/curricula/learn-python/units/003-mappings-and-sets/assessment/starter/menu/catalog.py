"""Normalized-key menu catalog with a configurable missing-price default."""

from collections import UserDict


def normalize_dish(name: str) -> str:
    """Normalize a dish name for case/whitespace-insensitive lookup."""
    raise NotImplementedError("Strip whitespace and casefold the name")


class Catalog(UserDict):
    """Maps normalized dish names to prices.

    A dish not present in the catalog reports self.default_price instead of
    raising, via __missing__.
    """

    def __init__(self, prices=None, default_price: float = 0.0) -> None:
        self.default_price = default_price
        super().__init__()
        if prices:
            for name, price in prices.items():
                self[name] = price

    def __setitem__(self, name, price) -> None:
        raise NotImplementedError("Store under the normalized name")

    def __getitem__(self, name):
        raise NotImplementedError("Look up by the normalized name")

    def __contains__(self, name) -> bool:
        raise NotImplementedError("Test membership by the normalized name")

    def __missing__(self, key):
        raise NotImplementedError("Return self.default_price for an unknown dish")


def merge_menus(base: dict, specials: dict) -> dict:
    """Merge two dish-name-to-price mappings.

    Both mappings' keys are normalized first. Specials override base on a
    conflicting normalized key. Returns a new plain dict; neither argument is
    mutated.
    """
    raise NotImplementedError("Normalize both mappings, then union with specials winning")
