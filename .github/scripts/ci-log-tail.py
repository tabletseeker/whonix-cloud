#!/usr/bin/env python3

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

# Streams stdin to a complete log file while continuously tailing n lines.
# Writes every incoming line immediately to <log_file> for artifact upload.
# Usage: ci-log-tail.py <log_file> [tail_lines=30] [ci_interval_sec=5.0]
# Overwrites n lines in place on interactive TTYs (0.5s refresh).
# Prints rolling n-line snapshots every <ci_interval_sec> in non-TTY CI logs.
# Always prints the final n lines when the input stream ends or fails.

import argparse
import collections
import os
import shutil
import sys
import time


def render_tail(buf: collections.deque, prev_lines: int, is_tty: bool, log_name: str, total: int) -> int:
    if not buf:
        return prev_lines

    if is_tty:
        cols = shutil.get_terminal_size((140, 40)).columns
        max_width = max(40, cols - 1)
        lines = [line[:max_width] for line in buf]
        prefix = f"\033[{prev_lines}F\033[J" if prev_lines > 0 else ""
        sys.stdout.write(prefix + "\n".join(lines) + "\n")
        sys.stdout.flush()
        return len(lines)

    stamp = time.strftime("%H:%M:%S", time.gmtime())
    header = f"\n=== [{stamp} UTC | total lines: {total}] Tail {len(buf)} of {log_name} ===\n"
    sys.stdout.write(header + "\n".join(buf) + "\n")
    sys.stdout.flush()
    return len(buf)


def main() -> int:
    parser = argparse.ArgumentParser(description="Write full stdin to log file and tail n lines to stdout.")
    parser.add_argument("log_file", help="Path to complete output log file")
    parser.add_argument("tail_lines", nargs="?", type=int, default=30, help="Number of tail lines to display")
    parser.add_argument("ci_interval_sec", nargs="?", type=float, default=5.0, help="Seconds between CI tail snapshots")
    args = parser.parse_args()

    sys.stdin.reconfigure(encoding="utf-8", errors="replace")
    os.makedirs(os.path.dirname(os.path.abspath(args.log_file)), exist_ok=True)

    is_tty = sys.stdout.isatty()
    interval = 0.5 if is_tty else args.ci_interval_sec
    log_name = os.path.basename(args.log_file)

    buf = collections.deque(maxlen=args.tail_lines)
    last_draw = 0.0
    drawn_lines = 0
    total_lines = 0

    with open(args.log_file, "w", encoding="utf-8", errors="replace") as log_file:
        for line in sys.stdin:
            log_file.write(line)
            log_file.flush()
            buf.append(line.rstrip())
            total_lines += 1

            now = time.monotonic()
            if now - last_draw >= interval:
                drawn_lines = render_tail(buf, drawn_lines, is_tty, log_name, total_lines)
                last_draw = now

    render_tail(buf, drawn_lines, is_tty, log_name, total_lines)
    return 0


if __name__ == "__main__":
    sys.exit(main())

