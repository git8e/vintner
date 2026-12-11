# Repository structure

Vintner keeps four kinds of content apart:

- **patch data** under `patches/`;
- **executable tooling** under `scripts/`;
- **documentation** under `docs/`;
- **third-party inputs and reference notes** under `vendor/`.

The root itself is intentionally small. `README.md` is the user-facing entry
point; `NOTICE.md` carries licensing and provenance.

## Top level

```text
.github/workflows/   CI entry points
docs/                project documentation
patches/             patch files, manifests and the patch catalog
scripts/             build, packaging and validation tools
vendor/              pinned upstream inputs, license texts and reference notes
NOTICE.md            sources and licenses
README.md            overview, usage and release format
```

## Placement rules

| Content | Location | Rules |
| --- | --- | --- |
| CI workflow | `.github/workflows/` | One workflow per pipeline; keep job logic in `scripts/`. |
| Documentation | `docs/` | English, uppercase `.md` names; start at [`README.md`](README.md). |
| Build or validation script | `scripts/` | Executable, lowercase kebab-case name; no patch data inside. |
| Shared shell helper | `scripts/` | Source it with `SCRIPT_DIR`-relative paths; do not duplicate path logic. |
| Patch file | `patches/<group>/` | Never place a patch at `patches/` root; the group is part of its identity. |
| Base patch | `patches/base/` | Applied to every flavor and every profile. |
| Optional general patch | `patches/anticheat/` or `patches/performance/` | Applied only when the group is selected. |
| Program patch | `patches/game/<program>/` | Listed in `patches/game/manifest`; one program per directory. |
| Patch inventory | `patches/catalog.json` | Exactly one entry per `.patch` or `.diff` file. |
| Vendored source/recipe | `vendor/<name>/` | A pinned copy of an upstream tree. |
| Reference note | `vendor/references/<name>.md` | Notes about a source that is deliberately not vendored. |
| Third-party license text | `vendor/licenses/` | Copied into artifacts when the corresponding component is bundled. |
| Generated output | outside the repo | `out/`, `build/`, `stage/`, archives and logs are ignored. |

## Naming conventions

- Scripts: `action-object.sh`, for example `build-macports.sh` or
  `prepare-overlay.sh`. Python tools use `action-object.py`.
- Documentation: short uppercase topic names, for example `PATCHES.md` and
  `CACHING.md`. The index is `docs/README.md`.
- Patch files: `<number>-<area>-<purpose>.patch` or `.diff`. Numbers are unique
  across the whole tree so the apply order remains readable.
- Program directories: lowercase, hyphenated executable or launcher family
  names, for example `duet-night-abyss/` and `starrail/`.
- Vendor trees: the upstream project name; reference notes use the project
  name as the filename.

## Patch groups

```text
patches/
  base/          required DXMT integration; no manifest needed
  anticheat/     optional general anti-cheat group; sorted by filename
  performance/   optional msync group; sorted by filename
  game/          optional program patches
    manifest     authoritative apply order for this group
    <program>/   one directory per program
```

Every group except `game` is applied in filename order. `game` is applied in
`manifest` order because some program patches share `kernelbase/process.c` and
`ws2_32/socket.c`. `scripts/check-catalog.py` checks that `catalog.json` covers
every patch file and that `manifest` covers every program patch.

## Tool responsibilities

| Tool | Responsibility |
| --- | --- |
| `scripts/resolve.sh` | Read the pinned recipe, resolve versions, normalize the group list, compute the release tag. |
| `scripts/prepare-overlay.sh` | Copy `vendor/macports-wine`, install the base patches and selected groups, update the Portfile. |
| `scripts/build-macports.sh` | Build a Wine port through MacPorts and stage the runtime files. |
| `scripts/build-crossover.sh` | Build only the Wine sources from the CodeWeavers source drop. |
| `scripts/package.sh` | Bundle dylibs, bake in DXMT, sign, create the tarball and manifest entry. |
| `scripts/verify.sh` | Check layout, exports, group purity and runtime startup. |
| `scripts/patch-groups.sh` | Shared group normalization and manifest-aware file listing. |
| `scripts/check-catalog.py` | Keep the catalog and the patch tree consistent. |

## Adding content

1. Choose the directory from the table above; do not add a new top-level
   directory unless the content is a new category.
2. Add the patch to the correct group. For `game`, also add it to `manifest`.
3. Add the patch entry to `patches/catalog.json`. Include the source project,
   commit or path, license and validation notes.
4. Run `python3 scripts/check-catalog.py`.
5. Test the exact patch with `patch -p1 --fuzz=0` against Wine 11.23 and compile
   the affected files.
6. Update `docs/PATCHES.md`, `docs/SOURCES.md` and `NOTICE.md` when provenance
   or licensing changes.
7. Update `README.md` only when the user-facing behavior changes.

## What not to commit

- Wine source trees, MacPorts build directories, `out/`, `stage/` and archives.
- Generated release JSON; it is produced by `package.sh` from the actual build.
- A patch copied into `scripts/` or a script copied into `patches/`.
- A program patch at the `game/` root instead of its own directory.
- A vendor tree without a pinned commit file.
