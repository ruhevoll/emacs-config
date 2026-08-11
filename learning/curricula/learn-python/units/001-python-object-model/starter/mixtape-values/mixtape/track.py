"""An immutable track value object."""


class Track:
    """A track has a title, an artist, and a duration in whole seconds."""

    def __init__(self, title: str, artist: str, duration_seconds: int) -> None:
        self.title = title
        self.artist = artist
        self.duration_seconds = duration_seconds

    def __repr__(self) -> str:
        raise NotImplementedError("Return an eval-round-trippable representation")

    def __eq__(self, other: object) -> bool:
        raise NotImplementedError("Compare title, artist, and duration_seconds for value equality")

    def __hash__(self) -> int:
        raise NotImplementedError("Return a hash consistent with __eq__")

    def __bool__(self) -> bool:
        # A track with zero duration represents an unplayable placeholder.
        return True
