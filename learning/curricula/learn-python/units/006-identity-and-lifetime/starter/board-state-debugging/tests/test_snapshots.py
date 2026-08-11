import unittest

from board.board import Board
from board.snapshots import archive_completed, snapshot


class SnapshotTests(unittest.TestCase):
    def test_snapshot_is_a_different_board(self):
        board = Board()
        snap = snapshot(board)
        self.assertIsNot(snap, board)

    def test_snapshot_is_independent_of_live_board(self):
        board = Board()
        board.add_task("todo", "Write tests")
        snap = snapshot(board)
        snap.add_task("todo", "Should not appear on live board")
        self.assertNotIn(
            "Should not appear on live board", board.tasks_in_column("todo")
        )

    def test_mutating_live_board_after_snapshot_does_not_affect_snapshot(self):
        board = Board()
        board.add_task("todo", "Original")
        snap = snapshot(board)
        board.add_task("todo", "Added after snapshot")
        self.assertNotIn("Added after snapshot", snap.tasks_in_column("todo"))


class ArchiveCompletedTests(unittest.TestCase):
    def test_archive_completed_collects_done_tasks(self):
        board = Board()
        board.add_task("done", "Task A")
        self.assertEqual(archive_completed(board), ["Task A"])

    def test_archive_completed_default_is_independent_per_call(self):
        first_board = Board()
        first_board.add_task("done", "Task A")
        first = archive_completed(first_board)

        second_board = Board()
        second_board.add_task("done", "Task B")
        second = archive_completed(second_board)

        self.assertEqual(first, ["Task A"])
        self.assertEqual(second, ["Task B"])

    def test_archive_completed_appends_to_a_supplied_list(self):
        board = Board()
        board.add_task("done", "Task A")
        existing = ["Earlier"]
        result = archive_completed(board, existing)
        self.assertIs(result, existing)
        self.assertEqual(result, ["Earlier", "Task A"])


if __name__ == "__main__":
    unittest.main()
