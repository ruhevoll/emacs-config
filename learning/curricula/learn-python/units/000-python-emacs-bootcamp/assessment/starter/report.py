"""A single-file class-grades report."""


def classify(score: int) -> str:
    """Return "PASS" if score is 60 or above, otherwise "FAIL"."""
    raise NotImplementedError("Use if/else on score")


def class_average(scores: list) -> float:
    """Return the average of scores, rounded to 1 decimal place.

    Return 0.0 if scores is empty.
    """
    raise NotImplementedError("Loop over scores, sum them, divide by the count, round to 1 place")


def summarize_class(names: list, scores: list) -> str:
    """Return a full class report as a single string.

    names and scores must be the same length; raise ValueError (with any
    message) if they are not. For each student, in order, build a line
    "  {name}: {score} ({status})" where status comes from classify(score).
    The full report is:

        Class Report
        Average: {class_average(scores), one decimal place}
        Passing: {count of PASS results}/{total students}
        {one line per student, each starting with two spaces, joined by newlines}

    See README.org for the exact expected text.
    """
    raise NotImplementedError("Validate lengths, build each line, then assemble the report")
