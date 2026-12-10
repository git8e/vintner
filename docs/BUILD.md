# Build details and limits

## What the artifact is

A `wine/` directory that contains everything needed to run Wine:

| Path | Contents | Source |
| --- | --- | --- |
| `bin/` | `wine`, `wineserver`, `wineboot`, ... | `port contents` `bin/*` |
| `lib/wine/x86_64-unix/` | `ntdll.so`, `winemac.so`, `winegstreamer.so`, ... | `lib/wine/*` |
| `lib/wine/x86_64-windows/` | builtin PE DLLs; DXMT's native `d3d11`/`dxgi`/`winemetal` | `lib/wine/*` + DXMT |
| `lib/*.dylib` | gnutls, freetype, SDL2, Vulkan, MoltenVK, pcap, inotify, ... | copied from `/opt/local`, rewritten to `@rpath` |
| `share/wine/` | `wine.inf`, fonts, `mono`/`gecko`, `nls`, `build-info.json` | `share/wine/*` |

Packaging does the following:

1. Rebase absolute symlinks that point at `/opt/local` or `/usr/local` onto the
   runtime, so the archive is relocatable.
2. Walk `otool -L` recursively, copy every host-local dylib into `wine/lib` and
   rewrite the install names to `@rpath/<basename>`.
3. Copy the `dlopen("libfoo.dylib")` libraries that `otool` cannot see, using a
   small allowlist. dyld finds them through the caller's `LC_RPATH`.
4. Add `@loader_path` to bundled dylibs and `@loader_path/../../` to unix
   modules, so transitive `@rpath` loads resolve from `wine/lib`.
5. Ad-hoc sign every Mach-O file (`codesign --force --sign -`).
6. `tar --no-xattrs -cJf`, then write the sha256 sidecar and
   `manifest-entry.json`.

`share/vulkan` is deliberately **not** packaged: MoltenVK's ICD manifests
hard-code `/opt/local/lib`, and DXMT talks to Metal directly without a Vulkan
ICD.

`/Library/Frameworks/GStreamer.framework` references are intentionally left
alone. The consuming app installs the shared framework and patches
`winegstreamer.so`; bundling ~350 MB into every runtime would just be deleted
again.

## Choosing a profile

Build `extras=""` first. Proton runs many games with unpatched Wine, so the
optional groups are not a default requirement. Add one group only for a
reproducible failure, and keep the result marked as an experiment; the base
artifact is the one marked `recommended` in its manifest entry.

## The two DXMT patches

CodeWeavers 26.3.0's Wine 11.0 tree neither exports `macdrv_functions` nor has
`dlls/winemetal`, so both patches are **always** applied:

- `patches/base/0014-winemac-DXMT-export.diff` exports the `macdrv_functions`
  table from `winemac.so` (a port of CodeWeavers hack 22435 to WineHQ 11.x).
- `patches/base/0015-winemetal-new-stub.diff` adds a `winemetal.dll` stub that
  DXMT replaces with its PE module.

`prepare-overlay.sh` installs them as `0900` and `0901` so they cannot collide
with the numbered CrossOver patches already in the MacPorts recipe. The
insertion anchor is
`0001-win32u-Enable-host-Vulkan-portability-enumeration.diff`, so both
`wine-devel` and the `wine-staging` subport inherit them.

## MacPorts route (devel / staging / stable)

1. Use the vendored `vendor/macports-wine` snapshot, or clone
   `Gcenx/macports-wine` at `overlay_ref` to test a newer recipe.
2. Add the base patches and the selected optional groups, then put the overlay
   **first** in `sources.conf` and run `port sync`.
3. `sudo port install wine-devel +gstreamer`. MacPorts must build the overlay's
   Portfile, not a stock binary archive.
4. Copy only `bin/*`, `lib/wine/*` and `share/wine/*` from `port contents`
   (that tree already contains the mono/gecko and fonts installed by MacPorts).
5. Hand the stage to `package.sh`.

The version comes from the Portfile's `github.setup` line. `resolve.sh` reads
the same line, so "nothing changed upstream" does not depend on an extra
version file.

**Source order matters.** MacPorts resolves a port name from the first source
in `sources.conf`. If the overlay is appended after the default source, the
stock `wine-devel` wins and the build silently lacks `macdrv_functions` and the
optional groups. The workflow prepends the overlay and asserts that
`port info --version wine-devel` matches the resolved Wine version before
building.

## CodeWeavers route (crossover)

1. Download
   `https://media.codeweavers.com/pub/crossover/source/crossover-sources-<version>.tar.gz`
   (26.3.0 is 149,054,023 bytes, sha256
   `ac99c8ca4b3848f3e81784135f023df266b61c2345726ea55a50b3e030dd6872`).
2. Extract `sources/wine` and apply both patches.
3. Install `llvm-mingw` and the rest of the dependencies through MacPorts, then
   `./configure`, `make`, `make install DESTDIR=...`.
4. Use `destroot/opt/local` as the stage for `package.sh`.

Limits:

- The source drop contains the **Wine** sources, redistributable under the
  LGPL. The CrossOver.app binary is not included and must not be redistributed.
- Every conclusion about the `crossover` flavor comes from static inspection of
  the sources; it has not completed a CI run here. Treat the first run as
  experimental.
- `resolve.sh` hard-codes the Wine version as 11.0 (the `VERSION` file in the
  source drop). Update it when CodeWeavers moves to a new Wine base.

## Runner limits

- `macos-15-intel` / `macos-26-intel`: 4 cores, 14 GB RAM, **about 14 GB free
  disk**. Xcode occupies 15-30 GB, so the job points `xcode-select` at the
  Command Line Tools and deletes `/Applications/Xcode*.app` first. If the runner
  image ever ships without the CLT, `configure` will fail.
- x86_64 output only. Apple Silicon runs it through Rosetta.
- `timeout-minutes: 360`. A cold build (dependencies plus Wine) is expected to
  take 90-150 minutes, close to but under the limit.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| `winemac.so does not export macdrv_functions` | patch missing from the Portfile, or `port sync` used a stale index |
| `port index resolves wine-devel to '11.18', expected 11.23` | the overlay is not first in `sources.conf`, so the stock port won |
| `expected Wine 11.23, got: wine-11.18` | a stock binary archive was installed instead of the local Portfile |
| `winemetal.dll still looks like the Wine stub` | 0015 not applied, or the DXMT tarball layout changed |
| `runtime references host-only paths` | a dylib was not collected; add its name to the allowlist in `package.sh` |
| `wine --version` fails | missing dylib (`DYLD_PRINT_LIBRARIES=1`) or a broken signature |
| `configure: error: ... gstreamer` | framework version or the `+gstreamer` dependency is missing |

## Version bumps

- **Wine**: nothing to do. `resolve.sh` reads the overlay Portfile, and the
  weekly schedule builds new versions automatically (existing releases are
  skipped).
- **DXMT**: `dxmt=auto` follows the latest stable release; pin a version to
  freeze it.
- **Patches**: replace the files in `patches/` or add one to a group.
  The patch hash changes, so the caches invalidate automatically. Remember that
  `PATCH_EXTRAS` is part of the cache keys and the release tag, so the base and
  group builds never overwrite each other.
- **Packaging logic**: after changing `package.sh`, bump `PACKAGE_VERSION` in the
  workflow, otherwise layer 1 keeps serving the old artifact.
