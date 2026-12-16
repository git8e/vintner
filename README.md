# Vintner

Reproducible, ready-to-run **macOS Wine runtimes**.

Vintner builds Wine from upstream sources on an Intel macOS runner, applies the
patches DXMT needs (plus optional groups on request), bakes a pinned DXMT
release into the runtime, and publishes a self-contained `tar.xz`. It is a build project, not a launcher: a
companion app downloads the tarball and uses it as-is, with no runtime
injection.

## What a release contains

```
wine-<wine>-<flavor>[-<groups>][-dxmt-<dxmt>][-r<revision>].tar.xz
wine-<...>.tar.xz.sha256
manifest-entry.json        # ready-to-paste entry for a launcher manifest
```

Inside the archive:

```
wine/
|-- bin/wine, bin/wineserver, bin/winecfg ...   (real executables)
|-- bin/vintner-gamemode                         # per-game bundle helper
|-- lib/wine/x86_64-unix/                       # ntdll.so, winemac.so, ...
|-- lib/wine/x86_64-windows/                    # builtin DLLs + DXMT's d3d11/dxgi/winemetal
|-- lib/*.dylib                                 # @rpath, no MacPorts needed
|-- lib/GStreamer.framework/                    # media framework + plugins when enabled
|-- share/vulkan/icd.d/MoltenVK_icd.json        # relocatable Vulkan ICD
`-- share/wine/                                 # wine.inf, fonts, mono, gecko, licenses, build-info.json
```

Every Mach-O file is ad-hoc signed, host-local dylib and `LC_RPATH` references
are rewritten to `@rpath`, absolute symlinks are rebased, and `@loader_path`
rpaths are seeded so transitively loaded libraries resolve from `wine/lib`.
With `gstreamer=true` (the default) the archive includes GStreamer and its
plugins, so media playback does not depend on a system framework or MacPorts.

Verify without MacPorts:

```sh
tar -xf wine-*.tar.xz
WINEPREFIX=$HOME/.wine-test ./wine/bin/wine --version
```

The base build is Wine plus the Gcenx recipe and the base patches (DXMT
exports, always-on native audio-follow, IME caret handling with a bottom-center
fallback, native Dock icon/startup handling, per-game bundle launch bounce, and a
default-output poll fallback). It contains no anti-cheat, msync or game-specific
patches, but it is not an unmodified upstream build: the recipe and those base
patches are required for the runtime. The published `r10` runtime includes all of
them; `r9`, `r8`, `r7` and `r6` remain available for bottles that already use them.
`r10` fixes the nested Game Mode bundle links that caused `r9` to exit with status 11.
The retired `r2`/`r3` entries are no longer part of the download catalog. The
per-game bundle is created at launch by `bin/vintner-gamemode`; the loader
publishes its Dock tile at game-process start, and `winemac.drv` bounces it at
the old 0.9 second cadence until a real window appears, without forced
activation. Old runtimes keep the launch-beacon path. The `extras` input adds
optional groups:

- `anticheat`: the general KMDF driver stack (`wdfldr.sys`, `wdf01000.sys`,
  `wpprecorder.sys`), the `RtlWalkFrameChain` guard and the Rosetta
  executable-page fix;
- `performance`: msync, which is compiled in but opt-in at runtime (start both
  the client and `wineserver` with `WINEMSYNC=1`);
- `game`: all program-specific patches. They are stored per title under
  `patches/game/<program>/` so they can be reviewed and replaced
  independently. The group currently covers HoYoPlay routing, Genshin launch
  arguments, Steam CEF defaults, HoYoProtect and HoYo network workarounds,
  Star Rail catalog stubs, Endfield dispatcher stubs and Hololive Dreams
  `SystemStartOptions`.

The base runtime is the default and the recommended first choice. Proton runs
many games without per-game patches, so the groups are compatibility
experiments, not prerequisites: test the base build first, then enable only the
group a specific title or launcher needs. They are available for `devel` 11.23
only; requesting one for `staging`, `stable` or `crossover` fails instead of
producing a mislabeled runtime.

## Workflow

`.github/workflows/build.yml`, triggered manually (`workflow_dispatch`) or
weekly on Monday.

| Input | Meaning |
| --- | --- |
| `flavor` | `devel` (WineHQ devel, currently 11.23), `staging`, `stable` (11.0), `crossover` (CodeWeavers sources) |
| `dxmt` | `auto` = latest stable DXMT release, or pin `0.81` / `0.80`, or `none` |
| `gstreamer` | Build and bundle GStreamer for media playback. Default on |
| `runtime_revision` | Release revision; values above 1 append `-rN` to the tag |
| `force` | Rebuild and overwrite an existing release |
| `publish` | Create a GitHub release. Default on |
| `runner` | `macos-15-intel` or `macos-26-intel` (x86_64 only) |
| `overlay_ref` | Test a `Gcenx/macports-wine` commit or branch instead of the vendored snapshot |
| `crossover_version` | CodeWeavers source drop used by the `crossover` flavor |
| `extras` | Comma-separated optional experimental groups: `anticheat`, `performance`, `game`. Empty = base runtime (recommended). `game` means all program-specific patches |

Normal builds use the Gcenx recipe and patches vendored in
`vendor/macports-wine`, pinned to a committed revision. They do not clone a
live repository. `overlay_ref` bypasses the snapshot to test a newer upstream
revision.

Release tags:

```
wine-<wine>-<flavor>[-<groups>][-dxmt-<dxmt>][-r<revision>]
wine-<wine>-crossover-<crossover>[-dxmt-<dxmt>][-r<revision>]

e.g. wine-11.23-devel-dxmt-0.81
     wine-11.23-devel-anticheat-game-dxmt-0.81
     wine-11.23-devel-dxmt-0.81-r3
```

`-r<revision>` is appended when `runtime_revision` is above 1, so an unchanged
Wine/DXMT/patch combination can publish a corrected runtime without moving or
overwriting the previous release tag.

## Caching

A full cold build (dependencies plus Wine) takes 90-150 minutes. Vintner caches
five things; a release/out/stage hit skips whole phases, while the compiler
cache shortens the remaining compile:

| Layer | Cached object | On hit |
| --- | --- | --- |
| 0 | the release already exists | the whole job is skipped |
| 1 | packaged `out/` (including the tarball) | no compile, no MacPorts, about 2 minutes |
| 2 | installed Wine tree `stage/` | no compile, only package and verify |
| 2.5 | host and PE compiler cache (`$RUNNER_TEMP/ccache`) | reuse unchanged objects; touched modules still compile |
| 3 | `/opt/local` (MacPorts dependencies) | compile Wine only |

Keys, invalidation rules and runner permissions are described in
[docs/CACHING.md](docs/CACHING.md). Build and packaging details, runner limits
and troubleshooting are in [docs/BUILD.md](docs/BUILD.md). Patch provenance,
including the optional groups, is documented in
[docs/PATCHES.md](docs/PATCHES.md); the source inventory and rejected work are
in [docs/SOURCES.md](docs/SOURCES.md) and [docs/ARCHIVE.md](docs/ARCHIVE.md).
Program-specific patches have their own
[README](patches/game/README.md). The documentation index is
[docs/README.md](docs/README.md).

## Consuming a release

`manifest-entry.json` is generated with the real checksum and download URL, so
it can be copied into a launcher's runtime manifest unchanged. The important
fields:

```json
{
  "id": "11.23-devel-dxmt-0.81",
  "track": "vintner-devel",
  "displayName": "Wine 11.23 devel + DXMT 0.81 (Vintner)",
  "version": "11.23",
  "revision": 1,
  "sha256": "<from the .sha256 sidecar>",
  "remoteURL": "https://github.com/<owner>/<repo>/releases/download/wine-11.23-devel-dxmt-0.81/wine-11.23-devel-dxmt-0.81.tar.xz",
  "renderBackend": "dxmt",
  "bundledDXMT": true,
  "patchProfile": "base",
  "nativeAudioFollow": true,
  "nativeDockIcon": true,
  "nativeGameMode": true,
  "archive": { "winePathInArchive": "wine" },
  "recommended": true
}
```

`bundledDXMT: true` tells the consuming app to use the DXMT libraries already
inside the archive instead of injecting its own. The base entry is marked
`recommended: true`; group builds keep the same shape but are `recommended:
false`. `patchProfile` is the comma-separated group list, `track` is for example
`vintner-devel-anticheat`, and the groups appear in the tag.
`nativeAudioFollow`, `nativeDockIcon` and `nativeGameMode` tell the launcher
which runtime-owned paths are available. Older runtimes omit the new fields or
set them to `false`, and keep the audio dylib, launch beacon and old Dock
handling.

GitHub redirects `github.com/.../releases/download/...` to
`release-assets.githubusercontent.com`. A client that validates only the
initial `remoteURL` and lets `URLSession` follow redirects works as-is; if a
client starts validating every hop, that host must be allowed too.

## Building locally

Requires the Xcode Command Line Tools, MacPorts and `llvm-mingw` (from
MacPorts):

```sh
# Put the local overlay first: MacPorts resolves duplicate port names from
# the first source in sources.conf.
WINE_VERSION=11.23 PATCH_EXTRAS=anticheat bash scripts/prepare-overlay.sh /tmp/macports-wine
# prepend file:///tmp/macports-wine to /opt/local/etc/macports/sources.conf
sudo portindex -q /tmp/macports-wine
sudo port sync

FLAVOR=devel GSTREAMER=true bash scripts/build-macports.sh wine-devel /tmp/stage

FLAVOR=devel WINE_VERSION=11.23 DXMT_VERSION=0.81 PATCH_EXTRAS=anticheat \
  DXMT_URL=https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz \
  DXMT_SHA256=476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3 \
  bash scripts/package.sh /tmp/stage /tmp/out

WINE_VERSION=11.23 DXMT_VERSION=0.81 PATCH_EXTRAS=anticheat bash scripts/verify.sh /tmp/out
```

Use `PATCH_EXTRAS` consistently for the overlay, package and verify steps. For
the base runtime, leave it empty or unset.

## Layout

```
.github/workflows/build.yml
docs/
  README.md             # documentation index and reading order
  STRUCTURE.md          # repository layout and file-placement rules
  BUILD.md              # pipeline details, limits, troubleshooting
  CACHING.md            # cache design
  PATCHES.md            # active patch layers and sources
  SOURCES.md            # data-source inventory and adoption decisions
  ARCHIVE.md            # rejected/deferred patches and reasons
patches/                # patch data only
  README.md             # directory guide and base-patch provenance
  catalog.json          # machine-readable inventory
  base/                 # required DXMT integration
  anticheat/            # optional general anti-cheat group
  performance/          # optional msync group
  game/                 # optional program patches
    manifest            # explicit apply order
    <program>/          # one directory per program
scripts/                # build and validation tools
  resolve.sh            # versions + "does anything need building?"
  prepare-overlay.sh    # copy the vendored overlay, add the selected groups
  build-macports.sh     # devel / staging / stable
  build-crossover.sh    # CodeWeavers source tree
  package.sh            # self-containment, DXMT, signing, tarball
  verify.sh             # artifact checks, including patch-group purity
  patch-groups.sh       # group normalization and manifest-aware listing
  check-catalog.py      # keeps catalog.json and the patch tree in sync
vendor/
  macports-wine/        # pinned Gcenx recipe + its patches
  references/           # Proton and Dawn Winery reference notes
  licenses/             # license texts copied into runtime artifacts
NOTICE.md               # sources and licenses
README.md               # user-facing overview
```

The rules for adding a new file are documented in
[docs/STRUCTURE.md](docs/STRUCTURE.md). In short: patch data goes under
`patches/`, executable tooling under `scripts/`, documentation under `docs/`,
and third-party inputs or reference notes under `vendor/`.

## Boundaries

- **x86_64 only.** Apple Silicon runs the result through Rosetta.
- **GStreamer is bundled when requested.** The default `gstreamer=true` build
  ships `GStreamer.framework`, its plugins and `gst-plugin-scanner` inside the
  runtime, so media playback works without a shared install. This adds roughly
  150 MB to the archive. A `gstreamer=false` build remains available for a
  minimal runtime and relies on the consuming app's shared framework.
- **Vulkan ICD is relocatable.** `share/vulkan/icd.d/MoltenVK_icd.json` points
  at the bundled `lib/libMoltenVK.dylib`; set `VK_ICD_FILENAMES` to that JSON
  when a tool does not search the runtime's `share/vulkan` directory.
- **`crossover` builds CodeWeavers' published Wine sources only.** CrossOver.app
  itself is not in the source drop and must never be redistributed. That flavor
  has not completed a real CI run yet; treat it as experimental.
- DXMT 0.81 PE files carry no Authenticode signature.

Sources and licenses: [NOTICE.md](NOTICE.md).
