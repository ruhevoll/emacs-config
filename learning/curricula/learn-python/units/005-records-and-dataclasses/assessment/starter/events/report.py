"""Stable timeline rendering, dispatched by structural pattern matching."""


def render_timeline(events: list) -> str:
    """Render events in order. See README.org for the exact stable format."""
    raise NotImplementedError("Use match to render each event kind's line")
