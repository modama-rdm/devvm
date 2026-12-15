#!/usr/bin/env python3
"""Run a command at a pseudo terminal and type a key's passphrase whenever ssh asks for it.

Usage: pty_drive.py SECONDS PASSPHRASE COMMAND [ARG...]

The command's output goes to standard output as it came. Last line, on standard error:
"prompts=N rc=R", R being 124 when the command did not end within SECONDS (it is then
killed). The e2e tests use it to run devvm with a key that needs a passphrase and no
ssh-agent, as a person at a terminal does (uellue-bot/werkstatt#114).
"""
import os
import pty
import select
import signal
import sys
import time

PROMPT = b"Enter passphrase for key"


def main():
    limit, passphrase, cmd = float(sys.argv[1]), sys.argv[2].encode(), sys.argv[3:]
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(cmd[0], cmd)
    seen, prompts, end = b"", 0, time.monotonic() + limit
    rc = None
    while True:
        left = end - time.monotonic()
        if left <= 0:
            # pty.fork's child leads a session of its own: its group goes with it
            os.killpg(pid, signal.SIGKILL)
            os.waitpid(pid, 0)
            rc = 124
            break
        ready, _, _ = select.select([fd], [], [], min(left, 1.0))
        if ready:
            try:
                data = os.read(fd, 4096)
            except OSError:
                data = b""
            if not data:
                break
            sys.stdout.buffer.write(data)
            sys.stdout.buffer.flush()
            seen += data
            # Each prompt is answered once, when its line has come
            while PROMPT in seen and b":" in seen[seen.index(PROMPT):]:
                prompts += 1
                os.write(fd, passphrase + b"\n")
                seen = seen[seen.index(PROMPT) + len(PROMPT):]
            # Enough for a prompt with a long key path, split across reads
            seen = seen[-4096:]
    if rc is None:
        _, status = os.waitpid(pid, 0)
        rc = os.waitstatus_to_exitcode(status)
        rc = 128 - rc if rc < 0 else rc
    print(f"prompts={prompts} rc={rc}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
