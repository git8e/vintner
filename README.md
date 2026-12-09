# Vintner

Reproducible, ready-to-run **macOS Wine runtimes**.

Vintner builds Wine from upstream sources on an Intel macOS runner, applies the
two patches DXMT needs, bakes a pinned DXMT release into the runtime, and
publishes a self-contained `tar.xz`. It is a build project, not a launcher: a
companion app downloads the tarball and uses it as-is, with no runtime
injection.

## What a release contains

```
wine-<wine>-<flavor>[-dxmt-<dxmt>].tar.xz
wine-<...>.tar.xz.sha256
manifest-entry.json        # ready-to-paste entry for a launcher manifest
```

Inside the archive:

```
wine/
|-- bin/wine, bin/wineserver, bin/winecfg ...   (real executables)
|-- lib/wine/x86_64-unix/                       # ntdll.so, winemac.so, ...
|-- lib/wine/x86_64-windows/                    # builtin DLLs + DXMT's d3d11/dxgi/winemetal
|-- lib/*.dylib                                 # @rpath, no MacPorts needed
`-- share/wine/                                 # wine.inf, fonts, mono, gecko, build-info.json
```

Every Mach-O file is ad-hoc signed, host-local dylib references are rewritten
to `@rpath`, absolute symlinks are rebased, and `@loader_path` rpaths are seeded
so transitively loaded libraries resolve from `wine/lib`.

Verify without MacPorts:

```sh
tar -xf wine-*.tar.xz
WINEPREFIX=$HOME/.wine-test ./wine/bin/wine --version
```

`devel` builds include the Wine 11.23 compatibility tier and msync. msync is
opt-in: start both the client and `wineserver` with `WINEMSYNC=1` to use it;
otherwise Wine keeps the default server-side synchronization path.

## Workflow

`.github/workflows/build.yml`, triggered manually (`workflow_dispatch`) or
weekly on Monday.

| Input | Meaning |
| --- | --- |
| `flavor` | `devel` (WineHQ devel, currently 11.23), `staging`, `stable` (11.0), `crossover` (CodeWeavers sources) |
| `dxmt` | `auto` = latest stable DXMT release, or pin `0.81` / `0.80`, or `none` |
| `gstreamer` | Build `winegstreamer` for media playback. Default on |
| `force` | Rebuild and overwrite an existing release |
| `publish` | Create a GitHub release. Default on |
| `runner` | `macos-15-intel` or `macos-26-intel` (x86_64 only) |
| `overlay_ref` | Pin the `Gcenx/macports-wine` commit; empty follows the default branch |
| `crossover_version` | CodeWeavers source drop used by the `crossover` flavor |

Release tags:

```
wine-<wine>-<flavor>[-dxmt-<dxmt>]
wine-<wine>-crossover-<crossover>[-dxmt-<dxmt>]

e.g. wine-11.23-devel-dxmt-0.81
```

## Caching

A full cold build (dependencies plus Wine) takes 90-150 minutes. Vintner splits
the work into four layers, and any hit skips everything below it:

| Layer | Cached object | On hit |
| --- | --- | --- |
| 0 | the release already exists | the whole job is skipped |
| 1 | packaged `out/` (including the tarball) | no compile, no MacPorts, about 2 minutes |
| 2 | installed Wine tree `stage/` | no compile, only package and verify |
| 3 | `/opt/local` (MacPorts dependencies) | compile Wine only |

Keys, invalidation rules and runner permissions are described in
[docs/CACHING.md](docs/CACHING.md). Build and packaging details, runner limits
and troubleshooting are in [docs/BUILD.md](docs/BUILD.md). Patch provenance,
including the verified Wine 11.23 compatibility tier, is documented in
[docs/PATCHES.md](docs/PATCHES.md).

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
  "archive": { "winePathInArchive": "wine" },
  "recommended": false
}
```

`bundledDXMT: true` tells the consuming app to use the DXMT libraries already
inside the archive instead of injecting its own.

GitHub redirects `github.com/.../releases/download/...` to
`release-assets.githubusercontent.com`. A client that validates only the
initial `remoteURL` and lets `URLSession` follow redirects works as-is; if a
client starts validating every hop, that host must be allowed too.

## Building locally

Requires the Xcode Command Line Tools, MacPorts and `llvm-mingw` (from
MacPorts):

```sh
bash scripts/prepare-overlay.sh /tmp/macports-wine
# add file:///tmp/macports-wine to /opt/local/etc/macports/sources.conf
sudo port sync

FLAVOR=devel GSTREAMER=true bash scripts/build-macports.sh wine-devel /tmp/stage

FLAVOR=devel WINE_VERSION=11.23 DXMT_VERSION=0.81 \
  DXMT_URL=https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz \
  DXMT_SHA256=476e59eccd974c3dc74510ea8a9d8d923684414ff1a67c3c76d919cc05eccbe3 \
  bash scripts/package.sh /tmp/stage /tmp/out

bash scripts/verify.sh /tmp/out
```

## Layout

```
.github/workflows/build.yml
scripts/
  resolve.sh            # versions + "does anything need building?"
  prepare-overlay.sh    # clone the MacPorts overlay, add the 0014/0015 patches
  build-macports.sh     # devel / staging / stable
  build-crossover.sh    # CodeWeavers source tree
  package.sh            # self-containment, DXMT, signing, tarball
  verify.sh             # artifact checks
  patches/              # 0014 / 0015, provenance in README
docs/
  BUILD.md              # pipeline details, limits, troubleshooting
  CACHING.md            # cache design
NOTICE.md               # sources and licenses
```

## Boundaries

- **x86_64 only.** Apple Silicon runs the result through Rosetta.
- **GStreamer is not bundled.** The consuming app installs the shared framework
  and patches `winegstreamer.so`; shipping ~350 MB per runtime only to have it
  replaced wastes space. Standalone media playback needs GStreamer 1.28.x.
- **`crossover` builds CodeWeavers' published Wine sources only.** CrossOver.app
  itself is not in the source drop and must never be redistributed. That flavor
  has not completed a real CI run yet; treat it as experimental.
- DXMT 0.81 PE files carry no Authenticode signature.

Sources and licenses: [NOTICE.md](NOTICE.md).
