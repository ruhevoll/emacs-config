"""Private evaluator for Unit 2; not copied into the learner workspace."""

import contextlib
import importlib
import io
import pathlib
import sys
import tempfile
import unittest
from collections import deque

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

records = importlib.import_module("dispatch.records")
queue_module = importlib.import_module("dispatch.queue")
report = importlib.import_module("dispatch.report")
cli = importlib.import_module("dispatch.cli")


class ParsingChecks(unittest.TestCase):
    def test_parse_open(self):
        self.assertEqual(
            records.parse_command("OPEN, T-1 , Nadia , 2 ", 3),
            ("open", "T-1", "Nadia", 2),
        )

    def test_parse_close(self):
        self.assertEqual(records.parse_command("CLOSE,T-1", 4), ("close", "T-1"))

    def test_parse_escalate(self):
        self.assertEqual(
            records.parse_command("ESCALATE,T-1,no response", 5),
            ("escalate", "T-1", "no response"),
        )

    def test_parse_rejects_unrecognized_shape(self):
        for text in ("OPEN,T-1", "CLOSE,", "ESCALATE,T-1", "BOGUS,T-1"):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "line 9"):
                records.parse_command(text, 9)

    def test_parse_commands_skips_blank_lines_and_counts_from_one(self):
        self.assertEqual(
            records.parse_commands(["\n", "OPEN,T-1,Nadia,1", "  ", "CLOSE,T-1"]),
            [("open", "T-1", "Nadia", 1), ("close", "T-1")],
        )
        with self.assertRaisesRegex(ValueError, "line 3"):
            records.parse_commands(["OPEN,T-1,Nadia,1", "\n", "BOGUS"])


class QueueChecks(unittest.TestCase):
    def test_open_close_and_escalate(self):
        commands = [
            ("open", "T-1", "Nadia", 2),
            ("open", "T-2", "Kofi", 1),
            ("escalate", "T-1", "no response"),
            ("close", "T-2"),
        ]
        queue, _history = queue_module.apply_commands(commands)
        self.assertEqual(queue, [("T-1", "Nadia", 2, "escalated")])

    def test_close_unknown_ticket_raises(self):
        with self.assertRaises(ValueError):
            queue_module.apply_commands([("close", "T-9")])

    def test_escalate_unknown_ticket_raises(self):
        with self.assertRaises(ValueError):
            queue_module.apply_commands([("escalate", "T-9", "why")])

    def test_history_is_bounded_and_oldest_first(self):
        commands = [
            ("open", "T-1", "Nadia", 1),
            ("open", "T-2", "Kofi", 2),
            ("open", "T-3", "Priya", 3),
            ("open", "T-4", "Ravi", 1),
        ]
        _queue, history = queue_module.apply_commands(commands, history_limit=2)
        self.assertIsInstance(history, deque)
        self.assertEqual(list(history), commands[-2:])

    def test_repeated_calls_do_not_share_state(self):
        first_commands = [("open", "T-1", "Nadia", 1)]
        second_commands = [("open", "T-2", "Kofi", 1)]
        first_queue, first_history = queue_module.apply_commands(first_commands)
        second_queue, _second_history = queue_module.apply_commands(second_commands)
        self.assertEqual(first_queue, [("T-1", "Nadia", 1, "open")])
        self.assertEqual(second_queue, [("T-2", "Kofi", 1, "open")])
        self.assertEqual(list(first_history), first_commands)

    def test_input_commands_are_unchanged(self):
        commands = [("open", "T-1", "Nadia", 1)]
        before = list(commands)
        queue_module.apply_commands(commands)
        self.assertEqual(commands, before)


class ReportChecks(unittest.TestCase):
    def test_render_queue_sorted_by_priority_then_id(self):
        queue = [
            ("T-2", "Kofi", 2, "open"),
            ("T-1", "Nadia", 1, "escalated"),
            ("T-3", "Priya", 1, "open"),
        ]
        self.assertEqual(
            report.render_queue(queue),
            "Queue:\n"
            "  [escalated] T-1 (Nadia) priority 1\n"
            "  [open] T-3 (Priya) priority 1\n"
            "  [open] T-2 (Kofi) priority 2",
        )

    def test_render_queue_empty(self):
        self.assertEqual(report.render_queue([]), "Queue: (empty)")

    def test_render_history_oldest_first(self):
        history = deque([("open", "T-1", "Nadia", 1), ("close", "T-1")], maxlen=3)
        self.assertEqual(
            report.render_history(history),
            "History:\n  open T-1 Nadia 1\n  close T-1",
        )

    def test_render_history_empty(self):
        self.assertEqual(report.render_history(deque(maxlen=3)), "History: (empty)")


class CliChecks(unittest.TestCase):
    def test_cli_boundary(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pathlib.Path(directory, "commands.txt")
            path.write_text(
                "OPEN,T-1,Nadia,2\nOPEN,T-2,Kofi,1\nESCALATE,T-1,no response\n",
                encoding="utf-8",
            )
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                status = cli.main([str(path)])
        self.assertEqual(status, 0)
        self.assertEqual(
            output.getvalue(),
            "Queue:\n"
            "  [open] T-2 (Kofi) priority 1\n"
            "  [escalated] T-1 (Nadia) priority 2\n"
            "History:\n"
            "  open T-1 Nadia 2\n"
            "  open T-2 Kofi 1\n"
            "  escalate T-1 no response\n",
        )


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)
