"""A validated, immutable trail-checkpoint record and a lightweight summary."""

from dataclasses import dataclass
from typing import NamedTuple


@dataclass(frozen=True, slots=True)
class Checkpoint:
    """An immutable, validated trail checkpoint.

    tags is a tuple (not a list) so that a Checkpoint remains hashable.
    """

    name: str
    distance_km: float
    elevation_m: int
    tags: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        raise NotImplementedError(
            "Raise ValueError if distance_km or elevation_m is negative"
        )


class CheckpointSummary(NamedTuple):
    """A lightweight, tuple-based view of a Checkpoint."""

    name: str
    distance_km: float


def summarize(checkpoint: Checkpoint) -> CheckpointSummary:
    """Return the CheckpointSummary for *checkpoint*."""
    raise NotImplementedError("Build a CheckpointSummary from the checkpoint's fields")
