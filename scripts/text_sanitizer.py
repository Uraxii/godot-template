"""Makes log lines, markers and other text safe to match and print.

Printable Unicode, including emoji and their joiners, stays as it is.
"""

import re
import sys
from pathlib import Path

ANSI = re.compile(
    r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b\n]*(?:\x07|\x1b\\)|[@-Z\\^_])"
)
UNSAFE = re.compile(
    r"[\x00-\x08\x0b-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069\ud800-\udfff]"
)


def _escape(match: re.Match) -> str:
    code = ord(match.group(0))
    return f"\\x{code:02x}" if code < 0x100 else f"\\u{code:04x}"


def sanitize(text: str) -> str:
    """Drops ANSI sequences and shows other unsafe characters as escapes.

    Tabs and newlines stay, and CRLF or CR becomes a newline.
    """
    text = ANSI.sub("", text.replace("\r\n", "\n").replace("\r", "\n"))
    return UNSAFE.sub(_escape, text)


def read_log(path: Path) -> str:
    """Reads a UTF-8 log that another process may still be writing."""
    return sanitize(path.read_bytes().decode("utf-8", errors="replace"))


def safe_print(text: str) -> None:
    """Prints sanitized text, even when stdout cannot encode all of it."""
    encoding = sys.stdout.encoding or "utf-8"
    print(sanitize(text).encode(encoding, "backslashreplace").decode(encoding))
