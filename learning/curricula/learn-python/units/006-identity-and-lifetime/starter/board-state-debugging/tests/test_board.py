import unittest

from board.board import Board


class BoardTests(unittest.TestCase):
    def test_add_task_appends_to_named_column(self):
        board = Board()
        board.add_task("todo", "Write tests")
        self.assertEqual(board.tasks_in_column("todo"), ["Write tests"])

    def test_tasks_in_column_returns_a_defensive_copy(self):
        board = Board()
        board.add_task("todo", "Alpha")
        tasks = board.tasks_in_column("todo")
        tasks.append("Injected")
        self.assertNotIn("Injected", board.tasks_in_column("todo"))

    def test_clearing_the_returned_list_does_not_clear_the_board(self):
        board = Board()
        board.add_task("todo", "Alpha")
        tasks = board.tasks_in_column("todo")
        tasks.clear()
        self.assertEqual(board.tasks_in_column("todo"), ["Alpha"])

    def test_two_boards_do_not_share_default_columns(self):
        first = Board()
        second = Board()
        first.add_task("todo", "Only on first")
        self.assertEqual(second.tasks_in_column("todo"), [])


if __name__ == "__main__":
    unittest.main()
