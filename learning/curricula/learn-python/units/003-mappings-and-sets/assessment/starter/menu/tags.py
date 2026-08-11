"""Dietary-tag indexing over a menu, expressed as set algebra."""


def build_tag_index(dish_tags: dict) -> dict:
    """Invert a dish-name -> set-of-tags mapping into a tag -> set-of-dishes index."""
    raise NotImplementedError("Invert the mapping, accumulating dish names per tag")


def dishes_with_all_tags(index: dict, tags: set) -> set:
    """Return dishes carrying every tag in *tags* (intersection).

    Returns an empty set when *tags* is empty.
    """
    raise NotImplementedError("Intersect the dish sets for each requested tag")


def dishes_with_any_tag(index: dict, tags: set) -> set:
    """Return dishes carrying at least one tag in *tags* (union).

    Returns an empty set when *tags* is empty.
    """
    raise NotImplementedError("Union the dish sets for each requested tag")
