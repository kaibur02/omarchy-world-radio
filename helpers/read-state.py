#!/usr/bin/env python3
"""Read a bounded UTF-8 state file without loading it into Quickshell first."""

import os
import stat
import sys

MISSING = 3
REJECTED = 4
MAX_BYTES = 4 * 1024 * 1024


def main(path, limit):
    if not 0 < limit <= MAX_BYTES:
        return REJECTED
    try:
        fd = os.open(path, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return MISSING
    except OSError:
        return REJECTED

    try:
        with os.fdopen(fd, "rb") as source:
            info = os.fstat(source.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_size > limit:
                return REJECTED
            # A regular file can grow between fstat and the read.
            content = source.read(limit + 1)
        if len(content) > limit:
            return REJECTED
        content.decode("utf-8", errors="strict")
        sys.stdout.buffer.write(content)
    except (OSError, UnicodeError):
        return REJECTED
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3 or not sys.argv[2].isascii() or not sys.argv[2].isdecimal():
        sys.exit(REJECTED)
    if len(sys.argv[2]) > 7:
        sys.exit(REJECTED)
    sys.exit(main(sys.argv[1], int(sys.argv[2])))
