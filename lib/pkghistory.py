#!/usr/bin/env python3
"""Map package names to the most recent matching shell-history command."""

from __future__ import annotations

import re
import sys
from pathlib import Path

TOKEN = re.compile(r"[A-Za-z0-9@._+-]+")
PREFIXES = {"sudo", "doas", "command", "builtin", "env", "nice", "nohup", "time", "chronic"}
PACMAN_LIKE = {"pacman", "yay"}
NON_INSTALL_S = set("siglcp")


def parse_zsh(path: Path) -> list[str]:
    commands: list[str] = []
    buf = ""
    for raw in path.read_text("utf-8", "replace").splitlines():
        if raw.startswith(": ") and ";" in raw:
            if buf:
                commands.append(buf)
            buf = raw.split(";", 1)[1]
            continue
        if not buf:
            buf = raw
            continue
        if buf.endswith("\\"):
            buf = buf[:-1] + raw.lstrip()
        else:
            buf += " " + raw.lstrip()
    if buf:
        commands.append(buf)
    return commands


def parse_bash(path: Path) -> list[str]:
    commands: list[str] = []
    for raw in path.read_text("utf-8", "replace").splitlines():
        if raw.startswith("#") and raw[1:].isdigit():
            continue
        commands.append(raw)
    return commands


def load_commands(home: Path) -> list[str]:
    commands: list[str] = []
    zsh = home / ".zsh_history"
    bash = home / ".bash_history"
    if zsh.is_file():
        commands.extend(parse_zsh(zsh))
    if bash.is_file():
        commands.extend(parse_bash(bash))
    return commands


def flatten(command: str) -> str:
    return " ".join(command.replace("\t", " ").split())


def invoked_program(command: str) -> tuple[str, list[str]]:
    tokens = command.split()
    i = 0
    while i < len(tokens):
        token = tokens[i]
        if token in PREFIXES or ("=" in token and not token.startswith("-")):
            i += 1
            continue
        break
    if i >= len(tokens):
        return "", []
    program = Path(tokens[i]).name
    return program, tokens[i + 1 :]


def args_are_install(program: str, args: list[str]) -> bool:
    short_flags: list[str] = []
    long_flags: list[str] = []
    operands: list[str] = []
    for arg in args:
        if arg == "--":
            continue
        if arg.startswith("--"):
            long_flags.append(arg.split("=", 1)[0])
        elif arg.startswith("-") and arg != "-":
            short_flags.append(arg[1:])
        else:
            operands.append(arg)

    if any(flag in {"--sync", "--upgrade", "--sysupgrade"} for flag in long_flags):
        return True
    if any(flag.startswith("U") for flag in short_flags):
        return True

    saw_sync = False
    for flag in short_flags:
        if "S" not in flag:
            continue
        saw_sync = True
        extra = flag.replace("S", "")
        if any(letter in NON_INSTALL_S for letter in extra):
            return False
        return True

    # yay foo is a search-and-install; bare yay is a system upgrade.
    if program == "yay" and not saw_sync and not short_flags and not long_flags:
        return bool(operands)

    return False


def is_install_command(command: str) -> bool:
    program, args = invoked_program(command)
    if program in PACMAN_LIKE and args_are_install(program, args):
        return True

    tokens = command.split()
    for i, token in enumerate(tokens):
        name = Path(token).name
        if name not in PACMAN_LIKE:
            continue
        if args_are_install(name, tokens[i + 1 :]):
            return True
    return False


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: pkghistory.py EXPLICIT_LIST HOME", file=sys.stderr)
        return 2

    packages = [
        line.strip()
        for line in Path(sys.argv[1]).read_text("utf-8", "replace").splitlines()
        if line.strip()
    ]
    wanted = set(packages)
    latest: dict[str, str] = {}

    for command in load_commands(Path(sys.argv[2])):
        flat = flatten(command)
        if not flat or is_install_command(flat):
            continue
        for token in TOKEN.findall(flat):
            if token in wanted:
                latest[token] = flat

    for pkg in packages:
        command = latest.get(pkg, "")
        found = "yes" if command else "no"
        print(f"{pkg}\t{found}\t{command}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
