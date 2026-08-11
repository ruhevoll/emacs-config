import unittest

from helpdesk.ticket import Ticket


class TicketReprTests(unittest.TestCase):
    def test_repr_reflects_actual_fields(self):
        ticket = Ticket("T-42", 3)
        rendered = repr(ticket)
        self.assertIn("T-42", rendered)
        self.assertIn("3", rendered)


class TicketEqualityTests(unittest.TestCase):
    def test_equal_when_both_fields_match(self):
        self.assertEqual(Ticket("T-1", 2), Ticket("T-1", 2))

    def test_unequal_when_priority_differs(self):
        self.assertNotEqual(Ticket("T-1", 2), Ticket("T-1", 5))

    def test_unequal_when_id_differs(self):
        self.assertNotEqual(Ticket("T-1", 2), Ticket("T-2", 2))


class TicketHashTests(unittest.TestCase):
    def test_ticket_is_hashable(self):
        hash(Ticket("T-1", 2))  # must not raise TypeError

    def test_equal_tickets_have_equal_hash(self):
        self.assertEqual(hash(Ticket("T-1", 2)), hash(Ticket("T-1", 2)))

    def test_usable_in_a_set(self):
        self.assertEqual(len({Ticket("T-1", 2), Ticket("T-1", 2)}), 1)


if __name__ == "__main__":
    unittest.main()
