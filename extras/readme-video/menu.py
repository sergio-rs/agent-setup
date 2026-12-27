#!/usr/bin/env python3
"""The states of a terminal menu, for a storyboard's installer: menu.py OUT.json DOWNS COMMAND...
Runs the command in an emulated terminal, presses Down that many times, saves each state as HTML and leaves with
Ctrl+C before anything is chosen. Run it with: uv run --with pyte menu.py ..."""

import fcntl, html, json, os, pty, select, struct, sys, termios, time
import pyte

out, downs, command = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
COLS, ROWS = 100, 30
ANSI = dict(
    black="#33363f",
    red="#f28b82",
    green="#81c995",
    brown="#fdd663",
    blue="#8ab4f8",
    magenta="#d7aefb",
    cyan="#78d9ec",
    white="#e8eaed",
    brightblack="#8c8c8c",
    brightred="#f6aea9",
    brightgreen="#a8dab5",
    brightbrown="#fde293",
    brightyellow="#fde293",
    brightblue="#aecbfa",
    brightmagenta="#e9d2fd",
    bfightmagenta="#e9d2fd",
    brightcyan="#a1e4f2",
    brightwhite="#ffffff",
)
SWAP = {"🖥️": "🟦", "✏️": "🟨"}  # pyte counts an emoji with a variation selector as narrow: a wide one holds its place
screen = pyte.Screen(COLS, ROWS)
stream = pyte.ByteStream(screen)
pid, fd = pty.fork()
if pid == 0:
    os.execvpe(command[0], command, dict(os.environ, TERM="xterm-256color", COLORTERM="truecolor", LANG="en_GB.UTF-8"))
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", ROWS, COLS, 0, 0))


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        if not select.select([fd], [], [], 0.1)[0]:
            continue
        try:
            data = os.read(fd, 65536)
        except OSError:
            return
        if b"\x1b[6n" in data:
            os.write(fd, b"\x1b[1;1R")
        for a, b in SWAP.items():
            data = data.replace(a.encode(), b.encode())
        stream.feed(
            data.replace(b"\x1b[2m", b"\x1b[38;2;140;140;140m").replace(b"\x1b[22m", b"\x1b[22;39m")
        )  # Nor has it faint text


def state():
    rows = []
    for y in range(ROWS):
        row, x = "", 0
        while x < COLS:
            c = screen.buffer[y][x]
            wide = x + 1 < COLS and screen.buffer[y][x + 1].data == ""
            css = (
                "" if c.fg == "default" else f"color:#{c.fg};" if len(c.fg) == 6 else f"color:{ANSI.get(c.fg, c.fg)};"
            ) + ("font-weight:700;" if c.bold else "")
            text = html.escape(c.data or " ")
            row += f'<i{' class="e"' if wide else ""} style="{css}">{text}</i>' if css or wide else text
            x += 2 if wide else 1
        rows.append(row.rstrip())
    s = "\n".join(rows).rstrip()
    for a, b in SWAP.items():
        s = s.replace(b, a)
    return s


pump(3)
states = [state()]
for _ in range(downs):
    os.write(fd, b"\x1b[B")
    pump(0.5)
    states.append(state())
os.write(fd, b"\x03")
pump(1)
try:
    os.kill(pid, 9)
except ProcessLookupError:
    pass
json.dump(states, open(out, "w"), ensure_ascii=False)
print("\n".join(screen.display).rstrip())
