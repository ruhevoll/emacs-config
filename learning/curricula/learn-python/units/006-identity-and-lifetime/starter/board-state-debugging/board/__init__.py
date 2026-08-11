"""A small task-board package. Contains planted shared-state defects."""

from .board import Board
from .snapshots import archive_completed, snapshot

__all__ = ["Board", "archive_completed", "snapshot"]
