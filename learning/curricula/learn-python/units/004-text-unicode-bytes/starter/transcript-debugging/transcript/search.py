"""Search and format transcript entries. Contains planted defects to repair."""


def contains_speaker(transcript_text: str, speaker_name: str) -> bool:
    """Return whether speaker_name appears as a speaker label in transcript_text."""
    # BUG: compares without normalizing first, so a combining-mark spelling
    # of a name fails to match a precomposed spelling that looks identical.
    return speaker_name in transcript_text


def format_tag(speaker_name: str, tag_bytes: bytes) -> str:
    """Return a display string combining a speaker name and a UTF-8-encoded tag."""
    # BUG: mixes str and bytes directly instead of decoding tag_bytes first.
    return speaker_name + tag_bytes
