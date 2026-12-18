"""Read only the remaining percentage from a local Devin CLI welcome screen."""
import fcntl
import os
import pty
import re
import select
import struct
import subprocess
import termios
import time


def remaining():
    parent, child = pty.openpty()
    fcntl.ioctl(child, termios.TIOCSWINSZ, struct.pack("HHHH", 36, 120, 0, 0))
    process = subprocess.Popen(["devin", "--process-model", "in-process", "--permission-mode", "normal"],
                               stdin=child, stderr=child, stdout=child, start_new_session=True)
    os.close(child)
    try:
        start = time.monotonic()
        text = b""
        while time.monotonic() - start < 65 and process.poll() is None:
            if not select.select([parent], [], [], 0.5)[0]:
                continue
            text += os.read(parent, 8192)
            plain = re.sub(rb"\x1b\[[0-?]*[ -/]*[@-~]", b"", text)
            match = re.search(rb"\bMax\s*.+?\s*(\d{1,3})%\s+remaining", plain)
            if match:
                return int(match.group(1))
        raise RuntimeError("Devin Max allowance could not be verified. No prompt sent.")
    finally:
        process.terminate()
        try:
            process.wait(4)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(4)
        os.close(parent)


if __name__ == "__main__":
    print(f"Max {remaining()}% remaining")
