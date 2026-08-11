"""A small mutable folder tree with safe ownership boundaries.

Folder objects form a tree: each Folder owns a list of file names and a
list of child Folder objects. External code must not be able to corrupt a
Folder's internal invariants (no duplicate file names; children only added
through add_subfolder) merely by mutating a value it was handed back.
"""


class Folder:
    def __init__(self, name: str) -> None:
        self.name = name
        self._files: list[str] = []
        self._subfolders: list["Folder"] = []

    def add_file(self, filename: str) -> None:
        """Add a file to this folder. Raises ValueError on a duplicate name."""
        if filename in self._files:
            raise ValueError(f"duplicate file: {filename}")
        self._files.append(filename)

    @property
    def files(self) -> list[str]:
        """Return this folder's own file names.

        Must be a defensive copy: mutating the returned list must not
        change this folder's actual files.
        """
        raise NotImplementedError("Return a defensive copy of the file list")

    def add_subfolder(self, folder: "Folder") -> None:
        """Add a child Folder. The same Folder object may not be added twice."""
        if folder in self._subfolders:
            raise ValueError(f"duplicate subfolder: {folder.name}")
        self._subfolders.append(folder)

    @property
    def subfolders(self) -> list["Folder"]:
        """Return this folder's child folders.

        Must be a defensive copy of the LIST (mutating the returned list —
        appending, removing, clearing — must not change this folder's
        actual children). The Folder objects inside it are deliberately the
        real, live child objects: navigating into a child and mutating it
        through its own methods is legitimate and must be reflected in the
        tree.
        """
        raise NotImplementedError("Return a defensive copy of the subfolder list")

    def subfolder_by_name(self, name: str) -> "Folder | None":
        """Return the actual child Folder with this name, or None.

        This is a deliberate live reference (not a copy): callers are
        expected to navigate into it and mutate it through its own methods.
        """
        raise NotImplementedError("Search self._subfolders by name")
