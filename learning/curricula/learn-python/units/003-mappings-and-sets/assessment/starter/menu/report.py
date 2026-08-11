"""Stable menu reporting kept separate from catalog and tag logic."""


def render_catalog(catalog) -> str:
    """Render dishes sorted alphabetically by normalized name.

    See README.org for the exact stable format expected by the tests.
    """
    raise NotImplementedError("Implement catalog rendering")


def render_tag_summary(index: dict) -> str:
    """Render tags sorted alphabetically with their dish counts.

    See README.org for the exact stable format expected by the tests.
    """
    raise NotImplementedError("Implement tag summary rendering")
