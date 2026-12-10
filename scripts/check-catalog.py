#!/usr/bin/env python3
"""Check that scripts/patches/catalog.json matches the patch tree."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "patches"
CATALOG = ROOT / "catalog.json"
PATCH_SUFFIXES = {".patch", ".diff"}


def patch_files() -> set[str]:
    return {
        str(path.relative_to(ROOT))
        for path in ROOT.rglob("*")
        if path.is_file() and path.suffix in PATCH_SUFFIXES
    }


def fail(message: str) -> None:
    print(f"catalog: {message}", file=sys.stderr)
    sys.exit(1)


def main() -> int:
    data = json.loads(CATALOG.read_text(encoding="utf-8"))
    entries = data.get("patches")
    if not isinstance(entries, list):
        fail("patches must be a list")

    catalogued: set[str] = set()
    for entry in entries:
        rel = entry.get("file")
        if not isinstance(rel, str) or not rel:
            fail("every entry needs a file")
        if rel in catalogued:
            fail(f"duplicate catalog entry: {rel}")
        catalogued.add(rel)
        path = ROOT / rel
        if not path.is_file():
            fail(f"catalog entry does not exist: {rel}")
        if not entry.get("group"):
            fail(f"missing group: {rel}")
        if not entry.get("scope"):
            fail(f"missing scope: {rel}")
        if not entry.get("source"):
            fail(f"missing source: {rel}")

    actual = patch_files()
    missing = sorted(actual - catalogued)
    extra = sorted(catalogued - actual)
    if missing:
        fail("uncatalogued patch files: " + ", ".join(missing))
    if extra:
        fail("catalog entries without files: " + ", ".join(extra))

    # The game group uses a manifest so nested program directories keep a
    # deterministic apply order. Check it is complete as well.
    game = ROOT / "game"
    manifest = game / "manifest"
    if not manifest.is_file():
        fail("game/manifest is missing")
    listed = []
    for line in manifest.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        listed.append(line)
        if not (game / line).is_file():
            fail(f"game/manifest points at a missing file: {line}")
    game_files = {
        str(path.relative_to(game))
        for path in game.rglob("*")
        if path.is_file() and path.suffix in PATCH_SUFFIXES
    }
    if set(listed) != game_files:
        fail("game/manifest does not list every game patch exactly once")

    counts: dict[str, int] = {}
    for entry in entries:
        group = entry["group"]
        counts[group] = counts.get(group, 0) + 1
    summary = ", ".join(f"{group}={counts[group]}" for group in sorted(counts))
    print(f"catalog: {len(entries)} patches ({summary}); game manifest complete")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
