"""Agent Deck's readers of omp and Tern data: readers.py VERB [ARGS...] prints tab-separated records.

The Luau side runs it off the UI thread and parses the output (sessions.luau, costs.luau,
quotas.luau). Paths are printed with forward slashes, which Windows and the parsers both take.
"""

import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
from pathlib import Path

USAGE = re.compile(rb'"usage":\{[^{}]*"cost":\{[^{}]*"total":([-0-9.eE+]+)')
CREDENTIAL = re.compile(rb'"credentialId":([0-9]+)')
SERVED_BY = re.compile(rb'"message":\{"role":"assistant".*"provider":"([^"]*)","model":"([^"]*)"')


def slashes(path):
    return str(path).replace("\\", "/")


def emit(*fields):
    parts = [field if isinstance(field, bytes) else str(field).encode() for field in fields]
    sys.stdout.buffer.write(b"\t".join(parts) + b"\n")


def tern_command():
    """The `tern` program; an app started from the desktop may not have it on its PATH."""
    places = [
        Path(os.environ.get("LOCALAPPDATA", ""), "Programs", "Tern", "tern.com"),
        Path("/Applications/Tern.app/Contents/MacOS/tern"),
        Path.home() / "Applications/Tern.app/Contents/MacOS/tern",
        Path.home() / ".local/bin/tern",
    ]
    found = next((str(place) for place in places if place.is_file()), "tern")
    return os.environ.get("TERN_EXE") or shutil.which("tern") or found


def session_header(line):
    """The session header with a forward-slash cwd; any other line as it is, cut at omp's read size."""
    if line.startswith(b'{"type":"session"'):
        try:
            header = json.loads(line)
            header["cwd"] = slashes(header["cwd"])
            line = json.dumps(header).encode()
        except (ValueError, KeyError):
            pass
    return line[:4096]


def scan(folder, keep):
    """The newest `keep` session files of each project folder: last write, first two lines, and
    whether a running omp holds the file open (not known on Windows, or without lsof)."""
    root = Path(folder)
    if not root.is_dir():
        return
    newest = []
    for project in sorted(path for path in root.iterdir() if path.is_dir()):
        for file in sorted(project.glob("*.jsonl"))[-int(keep):]:
            name = f"./{project.name}/{file.name}"
            try:
                with file.open("rb") as handle:
                    lines = [handle.readline().rstrip(b"\r\n") for _ in range(2)]
                emit("M", int(file.stat().st_mtime), name)
            except OSError:
                continue  # deleted or locked since the listing
            emit("F", name)
            for line in lines:
                emit("L", session_header(line))
            newest.append(str(file))
    lsof = shutil.which("lsof") or shutil.which("lsof", path="/usr/sbin:/usr/bin")
    if newest and lsof:
        held = subprocess.run([lsof, "-nP", "-Fn", "--", *newest], capture_output=True)
        for line in set(held.stdout.splitlines()):
            if line.startswith(b"n"):
                emit("O", line[1:])


def inspect():
    """`tern inspect --json`, cut down to each pane's omp session file."""
    result = subprocess.run([tern_command(), "inspect", "--json"], capture_output=True, check=True)
    panes = [
        {"pane": entry["pane"], "omp_session_file": slashes(entry["omp_session_file"])}
        for entry in json.loads(result.stdout).get("panes", [])
        if entry.get("omp_session_file")
    ]
    print(json.dumps({"panes": panes}))


def daemon_addresses():
    """Where a Tern session daemon listens: a named pipe on Windows, else `daemon.sock` in the
    runtime or settings folder. An elevated Tern on Windows has a daemon of its own."""
    if os.name == "nt":
        pipes = "\\\\.\\pipe\\"
        return [pipes + name for name in os.listdir(pipes) if name.startswith("tern-")]
    home, env = Path.home(), os.environ
    places = []
    if env.get("TERN_DAEMON_SOCKET"):
        places.append(Path(env["TERN_DAEMON_SOCKET"]))
    if env.get("TERN_CONFIG_DIR"):
        places.append(Path(env["TERN_CONFIG_DIR"], "daemon.sock"))
    if env.get("XDG_RUNTIME_DIR"):
        places += [Path(env["XDG_RUNTIME_DIR"], name, "daemon.sock") for name in ("tern", "Tern")]
    places += [
        home / "Library/Application Support/Tern/daemon.sock",
        Path(env.get("XDG_CONFIG_HOME") or home / ".config", "tern/daemon.sock"),
        Path(env.get("XDG_STATE_HOME") or home / ".local/state", "tern/daemon.sock"),
    ]
    return [str(place) for place in places if place.exists()]


def widths():
    """`<pane id> TAB <columns>` for each pane on screen, from the window itself.

    `tern inspect` keeps the old size of a pane for a while after it opens or its neighbour moves.
    `tern ctl` needs the session daemon's address, which Tern blanks for a plugin's processes;
    TERN_WINDOW_KEY still names the plugin's window.
    """
    for address in daemon_addresses():
        env = {**os.environ, "TERN_PANE_SOCKET": address}
        result = subprocess.run([tern_command(), "ctl", "state"], capture_output=True, env=env)
        if result.returncode == 0:
            for pane in json.loads(result.stdout)["panes"]:
                emit(pane["id"], pane["cols"])


def models(*files):
    """The model changes of each session file, and the model that served each reply."""
    for file in files:
        try:
            handle = open(file, "rb")
        except OSError:
            continue  # a new chat has no file until its first message
        with handle:
            for line in handle:
                if line.startswith(b'{"type":"model_change"'):
                    emit(file, "C", line.rstrip(b"\r\n"))
                elif line.startswith(b'{"type":"message"'):
                    served = SERVED_BY.search(line)
                    if served:
                        emit(file, "A", served[1] + b"/" + served[2])


def sizes(*mains):
    """The size of each session file and of every file in its session folder (its subagents)."""
    for main in mains:
        path = Path(main)
        for file in [path, *path.with_suffix("").rglob("*.jsonl")]:
            if file.is_file():
                emit(file.stat().st_size, slashes(file))


def costs(*triples):
    """For each start byte, size and path: the cost of each reply, and where the last line ends and starts."""
    for start, size, file in zip(triples[::3], triples[1::3], triples[2::3]):
        emit("F", start, size, file)
        end = last = int(start)
        try:
            with open(file, "rb") as handle:
                handle.seek(end)
                lines = handle.read(int(size) - end).splitlines(keepends=True)
        except OSError:
            continue
        for line in lines:
            # A last line with no newline counts one: an end past `size` marks it as cut.
            last, end = end, end + len(line.rstrip(b"\n")) + 1
            if line.startswith(b'{"type":"message"') and b'"role":"assistant"' in line:
                usage = USAGE.search(line)
                credential = usage and CREDENTIAL.search(line, usage.end())
                if credential:
                    emit("C", end, credential[1], usage[1])
        emit("E", end, last)


def sql(database, query):
    """The rows of a query, with the database opened read-only."""
    connection = sqlite3.connect(Path(database).as_uri() + "?mode=ro", uri=True)
    try:
        for row in connection.execute(query):
            emit(*("" if value is None else value for value in row))
    finally:
        connection.close()


def head(file):
    with open(file, "rb") as handle:
        sys.stdout.buffer.write(handle.read(4096))


VERBS = {verb.__name__: verb for verb in (scan, inspect, widths, models, sizes, costs, sql, head)}

if __name__ == "__main__":
    VERBS[sys.argv[1]](*sys.argv[2:])
