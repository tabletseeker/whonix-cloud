#!/usr/bin/env python3

## Copyright (C) 2026-2027 tabletseeker <tabletseeker-git@protonmail.com>
## See the LICENSE for conditions of reproduction or redistribution.
## All rights reserved by the repository maintainer

# Streams stdin to a complete log file while tailing output to stdout.
# Writes every incoming line immediately to <log_file> for artifact upload.
# Usage: ci-log-tail.py <log_file> [tail_lines=5] [ci_interval_sec=1.0]
# Overwrites n lines in place on interactive TTYs (0.5s refresh).
# Streams new lines (capped at tail_lines per interval) in non-TTY CI logs,
# flushes idle buffers on schedule, and prints a heartbeat during silent periods.

import argparse
import collections
import os
import select
import shutil
import sys
import time


def render_tty(buf: collections.deque, prev_lines: int) -> int:
    if not buf:
        return prev_lines
    cols = shutil.get_terminal_size((140, 40)).columns
    max_width = max(40, cols - 1)
    lines = [line[:max_width] for line in buf]
    prefix = f"\033[{prev_lines}F\033[J" if prev_lines > 0 else ""
    sys.stdout.write(prefix + "\n".join(lines) + "\n")
    sys.stdout.flush()
    return len(lines)


def flush_ci(pending: collections.deque, dropped: int, total: int) -> None:
    if not pending and dropped == 0:
        return
    if dropped > 0:
        sys.stdout.write(f"... [{dropped} lines truncated, total: {total}] ...\n")
    if pending:
        sys.stdout.write("\n".join(pending) + "\n")
    sys.stdout.flush()
    pending.clear()


def main() -> int:
    parser = argparse.ArgumentParser(description="Write full stdin to log file and tail output to stdout.")
    parser.add_argument("log_file", help="Path to complete output log file")
    parser.add_argument("tail_lines", nargs="?", type=int, default=5, help="TTY window size / max CI lines per interval")
    parser.add_argument("ci_interval_sec", nargs="?", type=float, default=1.0, help="Seconds between CI log flushes")
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.log_file)), exist_ok=True)

    is_tty = sys.stdout.isatty()
    interval = 0.5 if is_tty else args.ci_interval_sec
    poll_timeout = min(0.5, interval)

    fd = sys.stdin.fileno()
    os.set_blocking(fd, False)

    buf = collections.deque(maxlen=args.tail_lines)
    partial = bytearray()
    dropped = 0
    last_draw = time.monotonic()
    last_activity = last_draw
    drawn_lines = 0
    total_lines = 0
    eof = False

    with open(args.log_file, "w", encoding="utf-8", errors="replace") as log_file:
        while not eof:
            ready, _, _ = select.select([fd], [], [], poll_timeout)
            now = time.monotonic()

            if ready:
                while True:
                    try:
                        chunk = os.read(fd, 65536)
                    except BlockingIOError:
                        break
                    if not chunk:
                        eof = True
                        break
                    partial.extend(chunk)
                    last_activity = now

                while True:
                    nl = partial.find(b"\n")
                    cr = partial.find(b"\r")
                    if nl == -1 and cr == -1:
                        break

                    if nl != -1 and (cr == -1 or nl < cr):
                        idx = nl
                        step = 1
                    else:
                        idx = cr
                        # Wait for one more byte if \r is the very last byte in buffer
                        # so it deosn't split a \r\n pair across read chunks
                        if idx + 1 == len(partial) and not eof:
                            break
                        step = 2 if partial[idx + 1 : idx + 2] == b"\n" else 1

                    raw_line = bytes(partial[:idx])
                    del partial[: idx + step]

                    line = raw_line.decode("utf-8", errors="replace") + "\n"
                    log_file.write(line)
                    total_lines += 1

                    if not is_tty and len(buf) == buf.maxlen:
                        dropped += 1
                    buf.append(line.rstrip())
                log_file.flush()

            if now - last_draw >= interval:
                if is_tty:
                    drawn_lines = render_tty(buf, drawn_lines)
                else:
                    flush_ci(buf, dropped, total_lines)
                    dropped = 0
                last_draw = now

            if not is_tty and (now - last_activity >= 30.0):
                stamp = time.strftime("%H:%M:%S", time.gmtime())
                sys.stdout.write(f"[{stamp} UTC] Still running... (total lines logged: {total_lines})\n")
                sys.stdout.flush()
                last_activity = now

        if partial:
            line = partial.decode("utf-8", errors="replace")
            log_file.write(line + "\n")
            log_file.flush()
            total_lines += 1
            if not is_tty and len(buf) == buf.maxlen:
                dropped += 1
            buf.append(line.rstrip())

    if is_tty:
        render_tty(buf, drawn_lines)
    else:
        flush_ci(buf, dropped, total_lines)
    return 0


if __name__ == "__main__":
    sys.exit(main())

