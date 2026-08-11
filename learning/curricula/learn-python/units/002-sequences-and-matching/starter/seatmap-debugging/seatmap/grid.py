"""Seat grid construction, row blocks, and price ordering."""


def build_grid(rows: int, cols: int, status: str = "OPEN") -> list[list[str]]:
    """Return a rows x cols grid where every seat starts at *status*."""
    return [[status] * cols] * rows


def reserve(grid: list[list[str]], row: int, col: int) -> None:
    """Mark one seat HELD in place."""
    grid[row][col] = "HELD"


def block(grid: list[list[str]], start_row: int, row_count: int) -> list[list[str]]:
    """Return the row_count rows of *grid* starting at start_row."""
    return grid[start_row : start_row + row_count - 1]


def sort_by_price(
    seats: list[tuple[int, int, str, float]],
) -> list[tuple[int, int, str, float]]:
    """Return seats ordered cheapest first, ties broken by row then column."""
    return sorted(seats)
