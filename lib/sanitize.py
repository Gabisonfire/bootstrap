#!/usr/bin/env python3
"""Strip and detect private identifiers and credentials.

The term list is private and lives outside git (.local/sanitize/<profile>.terms).
One term per line, case-insensitive. Plain terms match on word boundaries, and a
space matches a space, '-', '_' or nothing. Lines starting with 're:' are regexes.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

MIN_TERMS = 10

SECRETS = [
    r"-----BEGIN [A-Z ]*PRIVATE KEY",
    r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b",
    r"\bgh[pousr]_[A-Za-z0-9]{30,}",
    r"\bgithub_pat_[A-Za-z0-9_]{30,}",
    r"\bglpat-[A-Za-z0-9_-]{16,}",
    r"\bxox[abeoprs]-[A-Za-z0-9-]{10,}",
    r"\bhvs\.[A-Za-z0-9_-]{20,}",
    r"\blin_(?:api|oauth)_[A-Za-z0-9]{20,}",
    r"\bglsa_[A-Za-z0-9_]{20,}",
    r"\bsk-[A-Za-z0-9_-]{20,}",
    r"\bAIza[A-Za-z0-9_-]{30,}",
    r"\beyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}",
    r"://[^/\s:@$'\"]+:[^/\s:@$'\"]+@",
    # A literal value assigned to a secret-looking name; $VAR and $(cmd) are fine.
    r"(?i:password|passwd|secret|token|api_?key|access_?key)[A-Za-z0-9_]*[\"']?"
    r"\s*[=:]\s*[\"']?(?=[A-Za-z0-9/+_.-]*[0-9])[A-Za-z0-9/+_.-]{16,}",
]
SECRET_RE = re.compile("|".join(f"(?:{p})" for p in SECRETS))

LINE_SUFFIXES = {"", ".sh", ".zsh", ".conf", ".ini", ".toml", ".txt", ".tsv", ".list"}
SHELL_NAMES = {".zshrc", ".bashrc", ".bash_profile", ".zprofile", ".profile"}
FUNC_START = re.compile(r"^(?:function\s+[\w-]+\s*(?:\(\s*\))?|[\w-]+\s*\(\s*\))\s*\{?\s*$")
FUNC_END = re.compile(r"^\}\s*;?\s*$")


class Terms:
    def __init__(self, path: Path):
        if not path.is_file():
            raise SystemExit(f"error: private term list is missing: {path}")
        text_parts, binary_parts = [], []
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("re:"):
                part = f"(?:{line[3:]})"
                literal = re.sub(r"\\.|\(\?[^)]*\)|\[[^]]*\]|[^A-Za-z0-9|]", "", line[3:])
                size = min(len(word) for word in literal.split("|"))
            else:
                body = r"[\s_-]?".join(re.escape(word) for word in line.split())
                part = f"(?<![A-Za-z0-9]){body}(?![A-Za-z0-9])"
                size = len(line)
            text_parts.append(part)
            # Short terms hit random bytes in images and fonts.
            if size >= 7:
                binary_parts.append(part)
        if len(text_parts) < MIN_TERMS:
            raise SystemExit(f"error: {path} has fewer than {MIN_TERMS} terms; refusing to trust it")
        self.text = re.compile("|".join(text_parts), re.IGNORECASE)
        self.binary = re.compile("|".join(binary_parts), re.IGNORECASE)


def is_binary(data: bytes) -> bool:
    return b"\0" in data[:8192]


def is_shell(path: Path) -> bool:
    return path.name in SHELL_NAMES or path.suffix in {".sh", ".zsh"}


def shell_blocks(lines: list[str]) -> list[list[str]]:
    """Group functions (with leading comments) and continued lines into units."""
    blocks: list[list[str]] = []
    i = 0
    while i < len(lines):
        if FUNC_START.match(lines[i]):
            end = next((j for j in range(i + 1, len(lines)) if FUNC_END.match(lines[j])), None)
            if end is not None:
                block = lines[i : end + 1]
                while blocks and len(blocks[-1]) == 1 and blocks[-1][0].startswith("#"):
                    block = blocks.pop() + block
                blocks.append(block)
                i = end + 1
                continue
        block = [lines[i]]
        while block[-1].rstrip("\n").endswith("\\") and i + 1 < len(lines):
            i += 1
            block.append(lines[i])
        blocks.append(block)
        i += 1
    return blocks


def strip_lines(text: str, shell: bool, terms: Terms) -> tuple[str, str, int]:
    lines = text.splitlines(keepends=True)
    blocks = shell_blocks(lines) if shell else [[line] for line in lines]
    kept, private, secrets = [], [], 0
    for block in blocks:
        chunk = "".join(block)
        if SECRET_RE.search(chunk):
            secrets += 1
        elif terms.text.search(chunk):
            private.append(chunk if chunk.endswith("\n") else chunk + "\n")
        else:
            kept.append(chunk)
    return "".join(kept), "".join(private), secrets


def load_jsonc(text: str):
    body = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("//"))
    return json.loads(re.sub(r",(\s*[}\]])", r"\1", body))


def strip_json(text: str, terms: Terms) -> tuple[str, str, int]:
    removed: dict[str, object] = {}
    secrets = 0

    def bad(value) -> bool:
        nonlocal secrets
        blob = json.dumps(value, ensure_ascii=False)
        if SECRET_RE.search(blob):
            secrets += 1
            return True
        return bool(terms.text.search(blob))

    def note(path: str, value) -> None:
        if not SECRET_RE.search(json.dumps(value, ensure_ascii=False)):
            removed[path] = value

    def walk(value, path: str):
        if isinstance(value, dict):
            out = {}
            for key, item in value.items():
                here = f"{path}/{key}"
                if bad(key) or (not isinstance(item, (dict, list)) and bad({key: item})):
                    note(here, item)
                else:
                    out[key] = walk(item, here)
            return out
        if isinstance(value, list):
            out = []
            for index, item in enumerate(value):
                if bad(item):
                    note(f"{path}/{index}", item)
                else:
                    out.append(item)
            return out
        return value

    clean = walk(load_jsonc(text), "")
    private = json.dumps(removed, indent=4, ensure_ascii=False) + "\n" if removed else ""
    return json.dumps(clean, indent=4, ensure_ascii=False) + "\n", private, secrets


def check_syntax(path: Path) -> None:
    if path.suffix == ".toml":
        import tomllib

        tomllib.loads(path.read_text(encoding="utf-8"))
    elif is_shell(path):
        shell = "bash" if path.name.startswith(".bash") or path.suffix == ".sh" else "zsh"
        subprocess.run([shell, "-n", str(path)], check=True)


def cmd_strip(args) -> int:
    terms = Terms(args.terms)
    for path in sorted(p for p in args.root.rglob("*") if p.is_file() and not p.is_symlink()):
        data = path.read_bytes()
        if is_binary(data):
            continue
        text = data.decode("utf-8", "surrogateescape")
        if not (terms.text.search(text) or SECRET_RE.search(text)):
            continue
        rel = path.relative_to(args.root)
        if path.suffix == ".json":
            clean, private, secrets = strip_json(text, terms)
        elif path.suffix in LINE_SUFFIXES:
            clean, private, secrets = strip_lines(text, is_shell(path), terms)
        else:
            continue  # Not safe to edit; the check step rejects it.
        path.write_bytes(clean.encode("utf-8", "surrogateescape"))
        check_syntax(path)
        if private:
            out = args.withheld / rel
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(private.encode("utf-8", "surrogateescape"))
            out.chmod(0o600)
        print(f"  stripped {rel}: {private.count(chr(10))} private lines, {secrets} secrets")
    return 0


def candidate_files(root: Path, git: bool) -> list[Path]:
    if not git:
        return sorted(p for p in root.rglob("*") if p.is_file() or p.is_symlink())
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-co", "--exclude-standard", "-z"],
        check=True,
        capture_output=True,
    ).stdout
    files = sorted({root / p.decode() for p in listed.split(b"\0") if p})
    return [p for p in files if p.is_symlink() or p.is_file()]


def cmd_check(args) -> int:
    terms = Terms(args.terms)
    failures = scanned = 0
    for path in candidate_files(args.root, args.git):
        rel = str(path.relative_to(args.root))
        if any(rel.startswith(prefix) for prefix in args.skip):
            continue
        scanned += 1
        hit = terms.text.search(rel)
        if hit:
            failures += 1
            print(f"private path: {rel} [{hit.group(0)}]", file=sys.stderr)
        data = str(path.readlink()).encode() if path.is_symlink() else path.read_bytes()
        if is_binary(data):
            hit = terms.binary.search(data.decode("latin-1"))
            if hit:
                failures += 1
                print(f"private binary content: {rel} [{hit.group(0)}]", file=sys.stderr)
            continue
        for number, line in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
            hit = terms.text.search(line)
            if hit:
                failures += 1
                print(f"private content: {rel}:{number} [{hit.group(0)}]", file=sys.stderr)
            if SECRET_RE.search(line):
                failures += 1
                print(f"credential: {rel}:{number}", file=sys.stderr)
    print(f"scanned {scanned} files, {failures} findings")
    return 1 if failures else 0


def cmd_text(args) -> int:
    terms = Terms(args.terms)
    return 1 if terms.text.search(args.value) or SECRET_RE.search(args.value) else 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--terms", type=Path, required=True)
    sub = parser.add_subparsers(required=True)
    strip = sub.add_parser("strip")
    strip.add_argument("root", type=Path)
    strip.add_argument("withheld", type=Path)
    strip.set_defaults(func=cmd_strip)
    check = sub.add_parser("check")
    check.add_argument("root", type=Path)
    check.add_argument("--git", action="store_true")
    check.add_argument("--skip", action="append", default=[])
    check.set_defaults(func=cmd_check)
    text = sub.add_parser("text")
    text.add_argument("value")
    text.set_defaults(func=cmd_text)
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
