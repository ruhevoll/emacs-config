"""Private evaluator for Unit 6; not copied into the learner workspace."""

import importlib
import pathlib
import sys
import unittest

workspace = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(workspace))

tree_module = importlib.import_module("folders.tree")
Folder = tree_module.Folder


class FileInvariantChecks(unittest.TestCase):
    def test_duplicate_file_raises(self):
        folder = Folder("root")
        folder.add_file("a.txt")
        with self.assertRaises(ValueError):
            folder.add_file("a.txt")

    def test_files_reports_added_files(self):
        folder = Folder("root")
        folder.add_file("a.txt")
        folder.add_file("b.txt")
        self.assertEqual(sorted(folder.files), ["a.txt", "b.txt"])


class FileListCorruptionChecks(unittest.TestCase):
    def test_appending_to_returned_files_does_not_corrupt_folder(self):
        folder = Folder("root")
        folder.add_file("a.txt")
        returned = folder.files
        returned.append("injected.txt")
        self.assertNotIn("injected.txt", folder.files)

    def test_clearing_returned_files_does_not_corrupt_folder(self):
        folder = Folder("root")
        folder.add_file("a.txt")
        returned = folder.files
        returned.clear()
        self.assertEqual(folder.files, ["a.txt"])

    def test_corrupting_returned_files_does_not_bypass_duplicate_check(self):
        folder = Folder("root")
        folder.add_file("a.txt")
        returned = folder.files
        returned.append("a.txt")  # attempt to sneak in a duplicate via the list
        folder.add_file("b.txt")  # legitimate call must still succeed normally
        self.assertEqual(sorted(set(folder.files)), ["a.txt", "b.txt"])


class SubfolderInvariantChecks(unittest.TestCase):
    def test_duplicate_subfolder_object_raises(self):
        root = Folder("root")
        child = Folder("child")
        root.add_subfolder(child)
        with self.assertRaises(ValueError):
            root.add_subfolder(child)

    def test_subfolders_reports_added_children(self):
        root = Folder("root")
        child_a = Folder("a")
        child_b = Folder("b")
        root.add_subfolder(child_a)
        root.add_subfolder(child_b)
        names = sorted(folder.name for folder in root.subfolders)
        self.assertEqual(names, ["a", "b"])


class SubfolderListCorruptionChecks(unittest.TestCase):
    def test_appending_to_returned_subfolders_does_not_corrupt_folder(self):
        root = Folder("root")
        root.add_subfolder(Folder("a"))
        returned = root.subfolders
        returned.append(Folder("injected"))
        self.assertEqual(len(root.subfolders), 1)

    def test_clearing_returned_subfolders_does_not_corrupt_folder(self):
        root = Folder("root")
        root.add_subfolder(Folder("a"))
        returned = root.subfolders
        returned.clear()
        self.assertEqual(len(root.subfolders), 1)


class SubfolderNavigationChecks(unittest.TestCase):
    def test_subfolder_by_name_returns_the_live_child(self):
        root = Folder("root")
        child = Folder("child")
        root.add_subfolder(child)
        found = root.subfolder_by_name("child")
        self.assertIs(found, child)

    def test_subfolder_by_name_returns_none_when_absent(self):
        root = Folder("root")
        self.assertIsNone(root.subfolder_by_name("missing"))

    def test_mutating_navigated_child_is_reflected_in_the_tree(self):
        root = Folder("root")
        root.add_subfolder(Folder("child"))
        found = root.subfolder_by_name("child")
        found.add_file("inside-child.txt")
        self.assertEqual(root.subfolder_by_name("child").files, ["inside-child.txt"])

    def test_child_guards_its_own_invariants_even_when_accessed_via_parent(self):
        root = Folder("root")
        root.add_subfolder(Folder("child"))
        found = root.subfolder_by_name("child")
        found.add_file("x.txt")
        with self.assertRaises(ValueError):
            found.add_file("x.txt")


class DeepStructureChecks(unittest.TestCase):
    def test_grandchild_is_reachable_and_independent(self):
        root = Folder("root")
        middle = Folder("middle")
        leaf = Folder("leaf")
        middle.add_subfolder(leaf)
        root.add_subfolder(middle)
        found_leaf = root.subfolder_by_name("middle").subfolder_by_name("leaf")
        self.assertIs(found_leaf, leaf)
        found_leaf.add_file("deep.txt")
        self.assertEqual(leaf.files, ["deep.txt"])
        # corrupting the list returned along the way must not affect the tree
        root.subfolder_by_name("middle").subfolders.clear()
        self.assertEqual(len(middle.subfolders), 1)


if __name__ == "__main__":
    result = unittest.main(argv=[sys.argv[0]], verbosity=2, exit=False)
    raise SystemExit(0 if result.result.wasSuccessful() else 1)
