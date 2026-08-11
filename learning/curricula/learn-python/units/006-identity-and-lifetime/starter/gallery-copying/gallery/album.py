"""A mutable photo album with controlled shallow/deep copy behavior."""

import copy
from dataclasses import dataclass, field


@dataclass
class Photo:
    """A single mutable photo record."""

    photo_id: str
    title: str
    tags: list[str] = field(default_factory=list)


class Album:
    """An ordered, mutable collection of Photo records.

    Album controls what copy.copy() and copy.deepcopy() mean for it:

    - copy.copy(album) must return a new Album with its own list, but the
      same Photo objects (mutating a shared Photo's tags is visible through
      both the original and the copy; adding/removing a photo on one does
      not affect the other, because the *lists* are independent).
    - copy.deepcopy(album) must return a new Album whose Photo objects are
      themselves independent copies, so mutating a Photo's tags in the deep
      copy never affects the original.
    """

    def __init__(self, photos: list[Photo] | None = None) -> None:
        self._photos: list[Photo] = list(photos) if photos else []

    def add_photo(self, photo: Photo) -> None:
        self._photos.append(photo)

    def photos(self) -> list[Photo]:
        """Return a defensive copy of the photo list (the Photo objects are shared)."""
        return list(self._photos)

    def __len__(self) -> int:
        return len(self._photos)

    def __copy__(self) -> "Album":
        raise NotImplementedError(
            "Return a new Album with a new list but the same Photo objects"
        )

    def __deepcopy__(self, memo: dict) -> "Album":
        raise NotImplementedError(
            "Return a new Album whose Photo objects are independently deep-copied "
            "(use copy.deepcopy(self._photos, memo))"
        )
