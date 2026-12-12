# Cache design

A full cold build (dependencies plus Wine) takes 90-150 minutes on a 4-core
Intel runner. Vintner caches five layers. Release/packaged/stage hits skip whole
phases, the compiler cache shortens the remaining compile, and the MacPorts
prefix cache avoids rebuilding dependencies. The compiler cache is the only
layer that survives a patch-only change.

## Layer 0: the release already exists

The `resolve` job (`ubuntu-latest`, tens of seconds) does two things:

1. Read the current Wine version from the vendored `vendor/macports-wine`
   Portfile (or from a remote ref when `overlay_ref` is set), or take the
   CrossOver version from the input.
2. Read the latest stable DXMT release from the GitHub API, download it and
   compute its sha256.

It assembles the tag `wine-<wine>-<flavor>[-<groups>][-dxmt-<dxmt>][-r<revision>]`
and checks it with `gh release view`. If the release exists and `force=false`,
`should_build=false` and the `build` job never starts.

This is the normal path for the weekly schedule: no upstream change means no
work at all.

## Layer 1: packaged artifact cache

- Path: `$RUNNER_TEMP/out` (contains `wine/`, the tarball, the sidecar and
  `build-info.json`)
- Key: `wine-out-<os>-<macOS major>-<wine>-<Portfile revision>-<flavor>-<gstreamer>-<groups>-<dxmt>-<patch hash>-r<runtime revision>-pkg<PACKAGE_VERSION>`
- On hit: skip disk cleanup, MacPorts, compile and packaging; only `verify.sh`
  plus upload/publish, about 2 minutes.

`Portfile revision` is a content hash of the vendored
`vendor/macports-wine` tree (or the upstream commit sha when `overlay_ref` is
set). It invalidates the cache when the Wine version stays the same but the
recipe or its patches change.

When it helps: a deleted release, a forced rebuild, or a `publish=false` trial
run followed by a real publish.

## Layer 2: Wine install tree cache

- Path: `$RUNNER_TEMP/stage`
- Key: same as layer 1, but **without** the DXMT version, runtime revision and
  `PACKAGE_VERSION`, plus `stage<STAGE_VERSION>`
- On hit: skip compilation; only DXMT injection, self-containment, packaging
  and verification. The stage includes the copied GStreamer framework when
  enabled, so a stage-cache hit does not need a second MacPorts install.

`<groups>` is the cache-safe `patch_slug` derived from `PATCH_EXTRAS`
(`anticheat-game-performance`), or `base` when it is empty. It is part of layers 1 and 2 so a base build never reuses a
tree with `wdfldr.sys`, msync or the game patches compiled in. The MacPorts
prefix (layer 3) is shared: the dependencies do not depend on the selection.

When it helps: only packaging or signing changed, or the previous run failed
after the build succeeded.

## Layer 2.5: compiler cache

- Path: `$RUNNER_TEMP/ccache`
- Key: `wine-ccache-<os>-<macOS major>-<wine>-v3`
- On hit: unchanged translation units are reused even when the patch hash
  changed.

This is the layer that makes patch iteration fast. Layers 1 and 2 include the
full patch hash, so a one-line patch change invalidates both. Ccache instead
hashes the preprocessed source and compiler command for each object, so only
the modules touched by the new patch recompile. The key deliberately excludes
the patch hash and Portfile hash; compiler flags and source contents are the
real inputs, and a changed flag simply misses that object.

`scripts/prepare-overlay.sh` adds a `+ccache` variant that selects MacPorts'
built-in `configure.ccache` support, and `scripts/build-macports.sh` passes the
variant only when `VINTNER_CCACHE=1`. A variant is used instead of an
environment conditional because `portindex` and `port install` can evaluate a
Portfile with different environments; the variant is visible to both. The same
script writes `ccache_dir` and `ccache_size 4G` to `macports.conf`, and MacPorts
prefixes the host `CC`/`CXX`/`OBJC` compilers with `ccache`. The variant also
puts a `clang` wrapper in the Portfile's `files` directory and passes it as
`--with-mingw`, so the llvm-mingw PE compiler is cached too. `ccache` hashes
the wrapper by content because its mtime changes on every checkout.

The cache is compressed and capped at 4 GB. It is uploaded only when the cache
key was not already present, so the first full build after a cache miss seeds
it; later patch-only builds reuse the base objects and recompile just the
changed files. A failed build never replaces a known-good cache.

When it helps: a second build after changing only `patches/`. The first build
after a cache miss still compiles everything, which is unavoidable.

## Packaging

The runtime archive is created with `xz -T0` when `xz` is available, using the
runner's cores instead of libarchive's single-threaded `-J`. The output is a
normal `.tar.xz`; this only changes packing time, not the installed tree.

## Layer 3: MacPorts prefix cache

- Path: `/opt/local`
- Key: `macports-<os>-<macOS major>-<gstreamer>-v1`, with prefix
  `restore-keys`
- On hit: compile Wine itself only; dependencies are already installed.

The layer-3 key intentionally does **not** include the Portfile revision:
configure flags can change while dependencies stay the same, and
`port install` adds anything new.

Before saving, the job tidies up:

- `port uninstall wine-*`: the Wine install tree is not part of this cache
  (layer 2 holds it).
- `port uninstall gstreamer.framework`: the framework is installed under
  `/opt/local/Library/Frameworks`. The complete framework is copied into the
  stage (and therefore layer 2) when `GSTREAMER=true`; removing the prefix copy
  keeps layer 3 smaller, but the MacPorts cache must be repopulated when a later
  run needs to build Wine again.
- Delete `/opt/local/var/macports/build` so multi-gigabyte intermediate objects
  do not enter the cache.
- `chmod -R a+rX` so `actions/cache`, running as the runner user, can read files
  that MacPorts installed as root.

Distfiles (Wine sources, GStreamer framework, mono/gecko) live under
`/opt/local/var/macports/distfiles` and are cached with layer 3, so nothing is
downloaded twice.

## Cache size

| Cache | Compressed, roughly |
| --- | --- |
| `/opt/local` | 0.8-1.2 GB |
| `stage` | 300-450 MB |
| `out` | 350-500 MB |
| `ccache` | up to 4 GB (compressed on save) |

GitHub allows 10 GB per repository, so there is headroom. Entries not accessed
for 7 days are evicted, which is another reason the workflow runs weekly.

## Permissions

`actions/cache` extracts as the runner user, while `/opt/local` normally belongs
to root. Before restoring:

```sh
sudo mkdir -p /opt/local
sudo chown -R "$(id -un):staff" /opt/local
```

After the restore, if `/opt/local/bin/port` exists the MacPorts package is not
installed again. When it is installed, the files go back to root ownership;
`sudo port` keeps working, and the next run chowns the prefix again.

## Forcing a rebuild

- Re-publish the same version: tick `force`; the job rebuilds and runs
  `gh release upload --clobber`.
- Packaging changed: bump `PACKAGE_VERSION`; layer 1 misses, layer 2 still
  applies.
- Full cold start: delete the cache entries under repository Settings ->
  Actions -> Caches.
