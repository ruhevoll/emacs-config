"""Count how many scores pass. Contains one planted bug to find and fix."""


def count_passing(scores: list, threshold: int = 60) -> int:
    """Return how many scores are greater than or equal to threshold.

    For example, count_passing([50, 60, 70], 60) should be 2, because 60
    and 70 both meet the threshold of 60.
    """
    count = 0
    for score in scores:
        if score > threshold:  # BUG: a score exactly at the threshold should also count
            count += 1
    return count
