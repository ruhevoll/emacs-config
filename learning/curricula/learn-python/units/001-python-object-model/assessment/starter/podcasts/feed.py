"""An ordered, filterable collection of podcast episodes."""

from collections.abc import Iterable

from .episode import Episode


class Feed:
    def __init__(self, episodes: Iterable[Episode]) -> None:
        self._episodes = list(episodes)

    def __len__(self) -> int:
        raise NotImplementedError("Return the number of episodes")

    def __iter__(self):
        raise NotImplementedError("Return a fresh iterator over the episodes, in order")

    def __contains__(self, episode: Episode) -> bool:
        raise NotImplementedError("Use Episode equality, not identity")

    def __call__(self, show: str) -> "Feed":
        raise NotImplementedError(
            "Return a new Feed containing only episodes whose show equals the argument"
        )
