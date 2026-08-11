"""A photo lookup cache that never keeps a photo alive by itself."""

import weakref

from .album import Photo


class PhotoRegistry:
    """Looks photos up by id without holding a strong reference to any of them.

    Once nothing outside the registry references a given Photo, it must
    disappear from the registry on its own (after garbage collection), not
    be kept alive merely because it was once registered.
    """

    def __init__(self) -> None:
        raise NotImplementedError("Back storage with a weakref.WeakValueDictionary")

    def register(self, photo: Photo) -> None:
        raise NotImplementedError("Store photo under photo.photo_id")

    def lookup(self, photo_id: str) -> Photo | None:
        raise NotImplementedError("Return the photo, or None if it is gone")

    def __len__(self) -> int:
        raise NotImplementedError("Return the number of currently-alive entries")
