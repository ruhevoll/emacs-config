import unittest

from expenses.reports import ExpenseCategory, ExpenseReport, dedupe_categories


class DedupeCategoriesTests(unittest.TestCase):
    def test_collapses_value_equal_categories(self):
        categories = [
            ExpenseCategory("Travel", 500.0),
            ExpenseCategory("Travel", 500.0),
        ]
        self.assertEqual(len(dedupe_categories(categories)), 1)

    def test_keeps_distinct_categories(self):
        categories = [
            ExpenseCategory("Travel", 500.0),
            ExpenseCategory("Meals", 200.0),
        ]
        self.assertEqual(len(dedupe_categories(categories)), 2)

    def test_different_budget_is_not_a_duplicate(self):
        categories = [
            ExpenseCategory("Travel", 500.0),
            ExpenseCategory("Travel", 600.0),
        ]
        self.assertEqual(len(dedupe_categories(categories)), 2)


class ExpenseReportClaimsTests(unittest.TestCase):
    def test_claims_are_independent_per_report(self):
        first = ExpenseReport("Alex")
        second = ExpenseReport("Sam")
        first.add_claim("lunch")
        self.assertEqual(second.claims, [])
        self.assertEqual(first.claims, ["lunch"])

    def test_new_report_starts_with_no_claims(self):
        report = ExpenseReport("Alex")
        self.assertEqual(report.claims, [])


if __name__ == "__main__":
    unittest.main()
