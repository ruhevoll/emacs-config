import unittest

from expenses.claims import Claim


class ClaimValidationTests(unittest.TestCase):
    def test_rejects_nonpositive_amount(self):
        with self.assertRaises(ValueError):
            Claim("C1", -5.0)

    def test_rejects_zero_amount(self):
        with self.assertRaises(ValueError):
            Claim("C1", 0.0)

    def test_accepts_positive_amount(self):
        claim = Claim("C1", 10.0)
        self.assertEqual(claim.amount, 10.0)
        self.assertFalse(claim.approved)


class ClaimApprovalTests(unittest.TestCase):
    def test_approved_copy_returns_a_new_instance(self):
        claim = Claim("C1", 10.0)
        approved = claim.approved_copy()
        self.assertIsNot(approved, claim)
        self.assertTrue(approved.approved)

    def test_approved_copy_does_not_mutate_the_original(self):
        claim = Claim("C1", 10.0)
        claim.approved_copy()
        self.assertFalse(claim.approved)

    def test_approved_copy_preserves_claim_id_and_amount(self):
        claim = Claim("C1", 10.0)
        approved = claim.approved_copy()
        self.assertEqual(approved.claim_id, "C1")
        self.assertEqual(approved.amount, 10.0)


if __name__ == "__main__":
    unittest.main()
