"""Board snapshotting and archiving. Contains planted defects to repair."""

import copy

from .board import Board


def snapshot(board: Board) -> Board:
    # BUG: copy.copy only shallow-copies the Board instance's __dict__, so
    # the returned Board's _columns is the SAME dict (and the same inner
    # lists) as the live board's. Mutating the "snapshot" mutates the board.
    return copy.copy(board)


def archive_completed(board: Board, archive: list[str] = []) -> list[str]:
    # BUG: the mutable default argument is created once, at function
    # definition time, and reused across every call that omits `archive`,
    # so unrelated calls silently accumulate into the same list.
    for title in board.tasks_in_column("done"):
        archive.append(title)
    return archive
