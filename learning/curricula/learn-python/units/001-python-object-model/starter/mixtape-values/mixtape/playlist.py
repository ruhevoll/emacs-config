"""A minimal ordered collection of tracks."""

from collections.abc import Iterable

from .track import Track


class Playlist:
    """An ordered, iterable collection of Track objects."""

    def __init__(self, tracks: Iterable[Track]) -> None:
        self._tracks = list(tracks)

    def __len__(self) -> int:
        raise NotImplementedError("Return the number of tracks")

    def __iter__(self):
        raise NotImplementedError("Return a fresh iterator over the tracks, in order")

    def __contains__(self, track: Track) -> bool:
        raise NotImplementedError("Use Track equality, not identity")
