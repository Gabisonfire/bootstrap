#!/usr/bin/env python3
"""Write and verify CHECKSUMS for the bootstrap git tree."""

from __future__ import annotations

import hashlib
import os
import subprocess
import sys
from pathlib import Path


def repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def git_paths(root: Path) -> list[str]:
    result = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-co", "--exclude-standard", "-z"],
        check=True,
        capture_output=True,
    )
    paths = [p.decode() for p in result.stdout.split(b"\0") if p]
    return sorted(p for p in paths if p != "CHECKSUMS")


def hash_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def hash_path(root: Path, rel: str) -> str:
    path = root / rel
    digest = hashlib.sha256()
    if path.is_symlink():
        digest.update(f"symlink:{os.readlink(path)}".encode())
        return digest.hexdigest()
    if path.is_file():
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()
    raise FileNotFoundError(rel)


def git_head_hash(root: Path, rel: str) -> str | None:
    listed = subprocess.run(
        ["git", "-C", str(root), "ls-tree", "-z", "HEAD", "--", rel],
        capture_output=True,
    )
    if listed.returncode != 0 or not listed.stdout:
        return None
    entry = listed.stdout.split(b"\0", 1)[0].decode()
    mode = entry.split(" ", 1)[0]
    blob = subprocess.run(
        ["git", "-C", str(root), "cat-file", "-p", f"HEAD:{rel}"],
        capture_output=True,
    )
    if blob.returncode != 0:
        return None
    if mode == "120000":
        return hash_bytes(b"symlink:" + blob.stdout)
    return hash_bytes(blob.stdout)


def write_checksums(root: Path) -> int:
    lines = [
        "# bootstrap repository checksums\n",
    ]
    count = 0
    for rel in git_paths(root):
        try:
            digest = hash_path(root, rel)
        except FileNotFoundError:
            print(f"cannot checksum {rel}", file=sys.stderr)
            return 1
        lines.append(f"{digest}  {rel}\n")
        count += 1
    (root / "CHECKSUMS").write_text("".join(lines), encoding="utf-8")
    print(count)
    return 0


def read_checksums(path: Path) -> dict[str, str]:
    entries: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        if not raw or raw.startswith("#"):
            continue
        digest, rel = raw.split("  ", 1)
        entries[rel] = digest
    return entries


def verify_checksums(root: Path, allow_local_mods: bool = True) -> int:
    checksum_file = root / "CHECKSUMS"
    if not checksum_file.is_file():
        print("missing CHECKSUMS", file=sys.stderr)
        return 1
    expected = read_checksums(checksum_file)
    actual_paths = set(git_paths(root))
    failed = 0
    for rel, digest in expected.items():
        try:
            actual = hash_path(root, rel)
        except FileNotFoundError:
            print(f"checksum missing: {rel}", file=sys.stderr)
            failed = 1
            continue
        if actual == digest:
            continue
        head = git_head_hash(root, rel) if allow_local_mods else None
        if head == digest:
            print(f"warning: locally modified: {rel}", file=sys.stderr)
            continue
        print(f"checksum mismatch: {rel}", file=sys.stderr)
        failed = 1
    for rel in sorted(actual_paths - set(expected)):
        print(f"file not listed in CHECKSUMS: {rel}", file=sys.stderr)
        failed = 1
    if failed:
        return 1
    print(len(expected))
    return 0


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in {"write", "verify", "verify-strict"}:
        print("usage: checksum.py write|verify|verify-strict", file=sys.stderr)
        return 2
    root = repo_root()
    if sys.argv[1] == "write":
        return write_checksums(root)
    return verify_checksums(root, allow_local_mods=(sys.argv[1] == "verify"))


if __name__ == "__main__":
    raise SystemExit(main())
