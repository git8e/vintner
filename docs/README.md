# Documentation

Start with the root [README](../README.md) for what Vintner builds and how to
consume a release.

## Overview

- [STRUCTURE.md](STRUCTURE.md) — repository layout, naming and placement rules.

## Building and testing

- [BUILD.md](BUILD.md) — local and CI build pipeline, runner limits,
  troubleshooting.
- [CACHING.md](CACHING.md) — cache layers, keys and invalidation.

## Patches

- [PATCHES.md](PATCHES.md) — active patch layers, group selection and purity
  checks.
- [SOURCES.md](SOURCES.md) — source inventory, pinned revisions and adoption
  criteria.
- [ARCHIVE.md](ARCHIVE.md) — removed, deferred and explicitly excluded work.

Patch data lives under [`patches/`](../patches/); see
[`patches/README.md`](../patches/README.md) for the directory guide.
