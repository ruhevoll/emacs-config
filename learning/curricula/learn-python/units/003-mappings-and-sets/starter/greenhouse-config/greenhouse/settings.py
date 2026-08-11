"""Normalized-key plant settings and layered configuration."""

from collections import ChainMap, UserDict


def normalize_plant(name: str) -> str:
    """Normalize a plant name for case/whitespace-insensitive lookup."""
    raise NotImplementedError("Strip whitespace and casefold the name")


class PlantSettings(UserDict):
    """Maps normalized plant names to their care settings."""

    def __setitem__(self, name, value):
        raise NotImplementedError("Store under the normalized name")

    def __getitem__(self, name):
        raise NotImplementedError("Look up by the normalized name")

    def __contains__(self, name):
        raise NotImplementedError("Test membership by the normalized name")


def layered_settings(*layers: dict) -> ChainMap:
    """Return a ChainMap over *layers*, earlier layers taking precedence."""
    raise NotImplementedError("Build a ChainMap preserving the given precedence")
