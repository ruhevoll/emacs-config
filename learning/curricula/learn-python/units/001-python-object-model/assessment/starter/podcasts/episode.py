"""Immutable podcast episode value object."""


class Episode:
    def __init__(self, show: str, title: str, duration_minutes: int) -> None:
        self.show = show
        self.title = title
        self.duration_minutes = duration_minutes

    def __repr__(self) -> str:
        raise NotImplementedError("Implement an eval-round-trippable representation")

    def __eq__(self, other: object) -> bool:
        raise NotImplementedError("Compare show, title, and duration_minutes")

    def __hash__(self) -> int:
        raise NotImplementedError("Return a hash consistent with __eq__")

    def __bool__(self) -> bool:
        raise NotImplementedError("False exactly when duration_minutes == 0")
