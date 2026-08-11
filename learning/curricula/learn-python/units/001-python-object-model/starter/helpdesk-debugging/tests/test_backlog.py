import unittest

from helpdesk.backlog import Backlog
from helpdesk.ticket import Ticket


class BacklogTests(unittest.TestCase):
    def setUp(self):
        self.tickets = [Ticket("T-1", 1), Ticket("T-2", 2), Ticket("T-3", 3)]
        self.backlog = Backlog(self.tickets)

    def test_len(self):
        self.assertEqual(len(self.backlog), 3)

    def test_contains_uses_ticket_equality(self):
        equal_but_distinct = Ticket("T-2", 2)
        self.assertIsNot(equal_but_distinct, self.tickets[1])
        self.assertIn(equal_but_distinct, self.backlog)

    def test_contains_false_for_absent_ticket(self):
        self.assertNotIn(Ticket("T-9", 9), self.backlog)

    def test_bool_true_when_nonempty(self):
        self.assertTrue(bool(self.backlog))

    def test_bool_false_when_empty(self):
        self.assertFalse(bool(Backlog([])))

    def test_iteration_is_repeatable(self):
        first_pass = list(self.backlog)
        second_pass = list(self.backlog)
        self.assertEqual(first_pass, self.tickets)
        self.assertEqual(second_pass, self.tickets)


if __name__ == "__main__":
    unittest.main()
