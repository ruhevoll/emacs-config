"""Set algebra for garden bed status."""


def unwatered(planted: set[str], watered: set[str]) -> set[str]:
    """Return plants that are planted but not yet watered today."""
    raise NotImplementedError("Express this as a set difference")


def shared_needs(bed_a: set[str], bed_b: set[str]) -> set[str]:
    """Return care needs common to both beds."""
    raise NotImplementedError("Express this as a set intersection")


def all_needs(bed_a: set[str], bed_b: set[str]) -> set[str]:
    """Return every care need present in either bed."""
    raise NotImplementedError("Express this as a set union")
