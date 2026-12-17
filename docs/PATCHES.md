# Patch set

Vintner applies patches in three layers:

1. the upstream Gcenx MacPorts recipe and its own patches;
2. the required base patches (`0900`-`0909`): DXMT integration, native
   audio-follow, native Dock icons and launch feedback, macOS IME handling,
   and application-controlled title bars;
3. optional patch groups selected at build time.

The base build (empty `PATCH_EXTRAS`) contains layers 1 and 2 only. It does not
contain anti-cheat, msync or program-specific code. It is not an unmodified
upstream build: the Gcenx recipe and the base patches remain, because the
runtime cannot be built or provide its native macOS integration without them.
The optional groups exist
only for the WineHQ 11.23 `devel` tree; requesting one for `staging`, `stable`
or `crossover` fails instead of producing a mislabeled runtime.

The machine-readable inventory is
[`patches/catalog.json`](../patches/catalog.json). Run
`python3 scripts/check-catalog.py` after changing any patch or manifest.

DXMT is a separate source tree. By default the runtime downloads an upstream
DXMT release; a build can instead use a patched DXMT release from
[`patches/dxmt/`](../patches/dxmt/). That patch is not applied to Wine.

## Source policy

The preferred source for a new **general** Wine patch is the Wine fork used by
Proton: <https://github.com/ValveSoftware/wine>, the `wine` submodule of
<https://github.com/valvesoftware/proton>. The reference point is Proton 11.0-3,
branch `proton_11.0`, commit
`957ac7cfa4f533fe995b3cccdddf9646b25f16f0`.

Proton runs a large set of games without per-game configuration. That is why the
base runtime is the default and the optional groups below are compatibility
experiments, not prerequisites. The Proton Wine fork targets Linux; a patch
adopted from it must be rebased onto WineHQ 11.23 and checked on macOS before it
enters an optional group. The exact adopted diff is vendored under
`patches/` with the upstream commit in its header.

### Dawn Winery

<https://dawn.wine/dawn-winery> maintains a large anime-game patch set. Its
`wine-dwproton` `_dw` branch is useful as a per-game reference, not as a macOS
base. The reference tag is `dwproton-11.0-18` (commit `c3f38661`).

- `1001`–`1003` come from the current `_dw` KMDF work
  (`1f430f1c`, `03cacd05`, `52a939ef`, `612f4dbc`) and replace the older
  `WdfVersionBind`/function-table approach.
- `1004` remains a snapshot of the older `dwproton-11.0-4` (commit `466b7879`).
- `1210`, `1220` and `1230` are program-scoped commits (`46f09637`,
  `4d4e006f`, `eafb9319`) rebased onto 11.23.
- The `dawn-signed` project signs PE binaries with a custom root CA. Vintner
  does not use or redistribute that approach: it is a security-sensitive
  workaround and requires trusting a third-party CA.

See [`vendor/references/dawn.md`](../vendor/references/dawn.md) and
[`docs/SOURCES.md`](SOURCES.md) for the adoption policy.

### BDIH wine-build

[`Bob-Ddong-Iri-Hoyo/wine-build`](https://github.com/Bob-Ddong-Iri-Hoyo/wine-build)
supplies the HoYoProtect stubs, HoYo network workarounds and launcher-specific
process hooks. Its repository is MIT; the patches modify Wine code under
LGPL-2.1-or-later. It is a reference for launcher compatibility, not a macOS
base.

## Selecting groups

The workflow input is a comma-separated list:

```text
extras = ""                              # base runtime (recommended)
extras = "anticheat"                     # general kernel-driver APIs
extras = "performance"                   # msync
extras = "game"                          # all program-specific patches
extras = "anticheat,performance,game"    # all optional groups
```

Program patches are stored under `patches/game/<program>/`, but the
`game` selector currently means the whole set. This keeps release tags and
cache keys stable while allowing each program to be reviewed or replaced on its
own. The apply order is defined by
[`patches/game/manifest`](../patches/game/manifest); see the
[program README](../patches/game/README.md) for per-title switches and
risks.

Locally, set `PATCH_EXTRAS` for `prepare-overlay.sh`, `package.sh` and
`verify.sh`. Groups are applied in a fixed order regardless of input order;
release tags list them alphabetically:

```text
wine-11.23-devel-dxmt-0.81
wine-11.23-devel-anticheat-dxmt-0.81
wine-11.23-devel-anticheat-game-performance-dxmt-0.81
```

## Base patches

Base patches live in [`patches/base/`](../patches/base/) and are applied by
`prepare-overlay.sh` to every MacPorts overlay flavor and patch profile. The
legacy `build-crossover.sh` still applies only the DXMT pair; the native
patches target the WineHQ 11.23 source tree.

| Patch | Source | Purpose |
| --- | --- | --- |
| `0014-winemac-DXMT-export.diff` | CodeWeavers CrossOver 26.3.0 (hack 22435), via `riverfog7/macports-wine`; ported to WineHQ 11.23 | Export the 80-byte `macdrv_functions` table from `winemac.so` so DXMT can create Metal views, and refresh the DXMT client surface when the window is resized |
| `0015-winemetal-new-stub.diff` | `riverfog7/macports-wine`; `configure` regenerated for WineHQ 11.23 | Add the `winemetal.dll` stub module that DXMT's PE module replaces |
| `0016-winecoreaudio-follow-default-output.diff` | Vintner; behavior-compatible with Whisky's audio-follow helper | Always add a CoreAudio property listener that retargets active shared-mode render streams when the macOS default output changes; no environment flag |
| `0017-winemac-native-app-icon.diff` | Vintner; behavior-compatible with Whisky's icon-template and launch helpers | Render Wine application icons as macOS squircles in the original `winemac.drv` icon path, and optionally publish/bounce the Dock tile before the first window |
| `0018-imm32-ime-caret-position.diff` | Wine merge request [!12077](https://gitlab.winehq.org/wine/wine/-/merge_requests/12077) (Masahito Suzuki), backported to WineHQ 11.23; the `winex11` hunk is omitted | Tell `winemac` where the composition caret or IME UI window is, query `IMR_QUERYCHARPOSITION`, and fall back to the caret, so the macOS candidate window follows the text field instead of appearing at the screen's top-left |
| `0020-winemac-launch-bounce.diff` | Vintner | Publish the per-game bundle Dock tile when the matching game process creates its Cocoa app, re-request the critical attention bounce every 0.9 s until a real visible Wine window exists, and do not force activation. Applies after `0017` and `0021`. |
| `0021-winemac-ime-fallback.diff` | Vintner | When an application never reports a composition rectangle, anchor the macOS candidate window near the bottom center (~5/6 height) of the focused Wine window instead of the screen origin. |
| `0022-winecoreaudio-default-output-poll.diff` | Vintner | Poll the default output device as an always-on fallback for CoreAudio listener notifications, so a display reconnect retargets running shared-mode streams even when the listener is missed. |
| `0023-loader-early-dock-tile.diff` | Vintner | Turn the matching game process into a foreground application in the Wine loader (`bin/wine`, built from `tools/wine/wine.c` in Wine 11.23), before `ntdll` and `winemac.drv` load, so the Dock tile appears at game-process start. |
| `0024-winemac-program-controlled-titlebar.diff` | Vintner | Send `WM_NCCALCSIZE` when a window is shown and use the final client rect to decide the Cocoa title bar. Applications that cover the title bar area get a borderless title bar while shadow, resize, and non-activating behavior are preserved. There is no policy switch and no per-application detection. |

The base patches are installed in sequence after `0900` so they cannot collide
with the numbered CrossOver patches already in the Gcenx Portfile. The `0014` port keeps
the DXMT ABI sizes but uses Wine 11.23's `WineWindow`, `WineContentView`,
`MTLDevice_id`, `WineMetalView` and `CAMetalLayer` types and a Wine 11.23
`macdrv_client_surface_create()` helper.

`0016` follows the default output device for active shared-mode render streams
and is always active when compiled in; there is no environment variable or
per-bottle toggle. Older runtimes without the patch keep the injected
AudioToolbox shim from the launcher.

`0017` replaces the launcher's `WhiskyIconTemplate.dylib` injection. The
`winemac.drv` image path now templates the executable icon before it reaches
`NSApplication`. The per-game bundle and the early Dock tile are described
under `0020` and `0023`; `WHISKY_DOCK_CLAIM` optionally names a file used with
`O_EXCL` so only one process in a multi-process launch publishes the tile.

`0018` is a backport of Wine merge request !12077. Wine's `winemac` driver
uses `ime_composition_rect` for `firstRectForCharacterRange:`, but that
rectangle stays `(0,0)` when an application never calls
`ImmSetCompositionWindow`. Some games position their IME with
`IMR_QUERYCHARPOSITION`, a Win32 caret, or the built-in IME UI window instead.
The backport reports all three to the driver, so the macOS candidate window
is anchored to the text field rather than the screen's top-left. `0021` adds a
bottom-center fallback for applications that report no rectangle at all: the
candidate window is horizontally centered and about 5/6 of the way down the
focused window. It applies only to the builtin `imm32` IME and does not affect
applications that use their own IME UI.

`0020` owns the native game launch tile. The runtime creates one application
bundle per game (name, icon, optional Game Mode category), and `winemac.drv`
only promotes the process whose Windows image path matches
`WHISKY_DOCK_GAME`. It starts a critical attention bounce when the Cocoa app
is available, cancels and re-requests it every 0.9 s to preserve the old
`BounceWatcher` cadence, and stops only when a real visible Wine window (at
least 120x90, not miniaturized, with visible content) exists. It deliberately
does not force foreground activation; macOS brings the app forward normally
when the window is shown. `0023` makes the same process a foreground application
in the Wine loader before `ntdll` or `winemac.drv` load, so the tile appears
at game-process start rather than when the first window is created. Wine 11.23
installs `bin/wine` from `tools/wine/wine.c`, so `0023` patches that launcher
(and keeps the in-tree `loader/main.c` behavior for build-tree runs). The early
loader writes the shared `WHISKY_DOCK_CLAIM` file and marks the process with
`WHISKY_DOCK_EARLY_OWNER` so `0020` takes over the same tile without creating a
second one. `0022` is a polling fallback for `0016`; it leaves an
already-correct stream alone and exits with the Wine process.

`0024` gives the application control of the native title bar the same way
Windows does: `WM_NCCALCSIZE` is delivered when a window is first shown even
with `SWP_NOSIZE`, and the final client rectangle decides both the Cocoa title
bar and the Cocoa window frame. If the client covers the title bar area, the
Cocoa title bar and its buttons are suppressed while shadow, resize, and
non-activating behavior remain intact. Uncovered non-client borders are not
pulled into the Cocoa content area, so hiding the title bar does not leave a
border around the client. There is no Wine or Whisky title bar setting and no
detection by process name, title, or class.

The behavior is included in `wine-11.23-devel-dxmt-0.81-r12`. Local runtime
tests on r12 confirmed that a custom-titlebar window (Windows window
`100,100,600,500`, final client `104,100..596,496`) gets a Cocoa frame of
exactly `492x396 @ (104,100)` with all client pixels painted, a normal titled
window keeps its `492x394 @ (104,102)` Cocoa frame with native title bar, a
full-client window stays `500x400 @ (100,100)`, and an isolated HoYoPlay
window's Cocoa frame matches its `1280x720` client rect at `(1280,661)` with
no uncovered border. Manual visual checks remain separate.

## DXMT source patch

DXMT is built from [3Shain/dxmt](https://github.com/3Shain/dxmt) when the
runtime needs the in-process Genshin frame-rate worker. The source patch lives
in [`patches/dxmt/`](../patches/dxmt/) and is applied before DXMT's Meson build.

| Patch | Source | Purpose |
| --- | --- | --- |
| `0001-fps-unlock.diff` | Vintner | Add `d3d11_fps_unlock.cpp` and start it from the first `D3D11CreateDeviceAndSwapChain` call. The worker reads `HK4E_FPS_CONFIG`, scans the game's `il2cpp` section, and updates the writable frame-rate slot in-process. It never calls `OpenProcess` or `WriteProcessMemory`. |

The worker is inert unless the launcher sets `HK4E_FPS_UNLOCK=1` in the game
process environment. It also reads `HK4E_FPS_STATUS` and `HK4E_FPS_LOG` for the
UI. The launcher only sets these variables for the game process, so other Wine
processes in the prefix never start a worker. The target is clamped to 30-240
FPS; the optional power-save mode uses 10 FPS while the game window is not
foreground.

Build a patched DXMT release with
[`scripts/build-dxmt-fps.sh`](../scripts/build-dxmt-fps.sh), or run the
`DXMT FPS build` workflow. The release asset has the same layout as an upstream
DXMT tarball, so the runtime build can consume it with `dxmt_url` and
`dxmt_fps=true` without changing the Wine patch set. The resulting runtime
manifest records `inProcessFPS: true`.

## `anticheat` group

These patches supply kernel-driver and anti-cheat APIs that Wine does not
implement. They do not bypass checks; the game and its server still decide
whether the runtime is accepted. This group predates the Proton reference and
is experimental, not a required part of the base runtime.

| Patch | Source | Purpose |
| --- | --- | --- |
| `1000-ntdll-CW-HACK-18947.diff` | CodeWeavers CrossOver 26.3.0 | Invalidate Rosetta's translated code after another process writes to an executable page |
| `1001-wdfldr-Add-KMDF-library-loader.patch` | Dawn Winery `_dw` commits `1f430f1c` + `03cacd05` | Add `wdfldr.sys`: KMDF component loader and `WdfRegisterLibrary` |
| `1002-wdf01000-Add-KMDF-stub.patch` | Dawn Winery `_dw` commit `52a939ef` | Add `wdf01000.sys`, the KMDF stub and service registration in `wine.inf` |
| `1003-wpprecorder-Add-stub.patch` | Dawn Winery `_dw` commit `612f4dbc` | Add the `wpprecorder.sys` stub library |
| `1004-ntdll-Stop-unwinding-on-access-violation.patch` | Dawn Wine `dwproton-11.0-4` | Stop `RtlWalkFrameChain` on an access violation instead of crashing |
| `1006-configure-wdf-drivers.patch` | Vintner | Add the three KMDF modules to the generated `configure` so they are built |

`1001`–`1003` provide the KMDF loader path used by kernel drivers such as
Denuvo Anti-Cheat and SteelSeries. `wdf01000.sys` is registered as the
`Wdf01000` service; `wdfldr.sys` loads it through
`\Registry\Machine\System\CurrentControlSet\Control\Wdf\Kmdf`. `1004` covers
anti-cheat and obfuscated code that walks a corrupted stack. `1000` fixes code
writes that Rosetta otherwise ignores.

`1001`–`1003` replace the earlier `WdfVersionBind`/function-table patches.
Dawn reverted that approach in `b73b44bf`, `915f1ae7` and `862497d9`; do not
re-add the old files on top of the new stack.

`1006` is needed because MacPorts does not run `autoconf`: it patches the
generated `configure` script directly. `verify.sh` fails an `anticheat` build
if `wdfldr.sys`, `wdf01000.sys` or `wpprecorder.sys` is missing, or if the
`Wdf01000` service is not registered. A base build must contain none of them.

HoYoProtect moved to the program layer (`game/hoyo/1005...`). It is a
HoYoverse-specific driver, not a general anti-cheat API.

## `performance` group

| Patch | Source | Purpose |
| --- | --- | --- |
| `1007-msync.patch` | CodeWeavers CrossOver 26.3.0, forward-ported via BDIH | Mach-semaphore fast synchronization in `ntdll` and `wineserver` |

msync replaces wineserver round-trips for events, mutexes and semaphores with
shared-memory Mach primitives. It is compiled in but **inactive by default**:
start both the client and `wineserver` with `WINEMSYNC=1` to use it. Otherwise
Wine keeps the normal server path. The server and client must agree, or `ntdll`
exits with an error. `verify.sh` checks that `WINEMSYNC` is present only when
the `performance` group is selected.

## `game` group

Program patches are off by default, apply after the other optional groups, and
are experimental. Each directory is independent; the manifest defines the
dependency order. The full details are in
[`patches/game/README.md`](../patches/game/README.md).

| Program | Patch | Source | Purpose / switch |
| --- | --- | --- | --- |
| `hoyo/` | `1005-hoyoprotect-service-and-device-stubs.patch` | BDIH `hoyo/0015` | Fake HoYoProtect driver, device and service responses |
| `hoyoplay/` | `1100-kernelbase-hoyoplay-routing.patch` | BDIH `hoyo/0007` (includes `0008`) | Route HoYoPlay child processes through an external stub; `WINE_HOYO_*` |
| `genshin/` | `1101-kernelbase-genshin-launch-args.patch` | BDIH `hoyo/0010` | Genshin launch arguments; `WINE_HOYO_GENSHIN_ARGS`; apply after `1100` |
| `steam/` | `1102-kernelbase-steamwebhelper-args.patch` | BDIH `steam/0012` | Steam CEF defaults; `WINE_STEAMWEBHELPER_ARGS` |
| `hoyo/` | `1200-ws2_32-hoyo-timeout-fix.patch` | BDIH `hoyo/0001` (Dawn `d213e972`) | Opt-in curl timeout repair; `WINE_ENABLE_TIMEOUT_FIX=1` |
| `hoyo/` | `1201-ws2_32-hoyo-disconnect-gate.patch` | BDIH `hoyo/0009` | Opt-in startup disconnect gate; `WINE_ENABLE_DISCONNECT=1`; apply after `1200` |
| `starrail/` | `1210-wintrust-stub-catalog-apis.patch` | Dawn `46f09637` | Star Rail catalog stubs; disable with `WINE_DISABLE_CRYPTSTUB=1` |
| `duet-night-abyss/` | `1220-kernel32-dispatcher-spoof.patch` | Dawn `4d4e006f` | Endfield/EM-Win64-Shipping dispatcher stubs; `PROTON_ENABLE_INT3_HACK=1` |
| `hololive/` | `1230-wine-inf-system-start-options.patch` | Dawn `eafb9319` | `SystemStartOptions=NOEXECUTE=OPTIN` for Hololive Dreams |

The patches are executable-name gated where possible. `1005` and `1230` are
broader; they are still only compiled into a `game` build. `1200` walks the
process heap and writes a fixed offset; `1220` returns an `int3` stub. Both are
opt-in for that reason and should be treated as experimental. A game that works
without them should use the base or `anticheat` build.

`1100` writes a `.pid` report and uses `WINE_HOYO_STUB_*` environment variables;
the default ZZZ target is `C:\windows\system32\steam.exe`. It can terminate the
parent process when configured to do so. `1102` honours
`WINE_STEAMWEBHELPER_ARGS` and skips crashpad/host-resolver children. These are
launcher compatibility helpers, not anti-cheat bypasses.

## Validation and purity

- Every active patch applies with `patch -p1 --fuzz=0` to Wine 11.23 in the
  order above.
- The previously published base patches are compile-tested in CI. The new
  `0016`/`0017` files have been compiled into a Wine 11.23 x86_64 build. A
  clean-prefix run of `0017` created the Dock claim file and registered the
  Wine process as a foreground application. Output-device switching, the
  visual icon result and the full multi-process single-tile path are still
  required before a runtime can advertise both native features.
- `scripts/check-catalog.py` verifies that every patch file has one catalog
  entry and that `game/manifest` lists every program patch.
- `verify.sh` checks that base builds contain none of the optional markers, and
  that a selected group contains the expected modules, registry values and
  binary strings.
- The optional groups are compile-tested, not validated end-to-end against
  every game. Do not describe a group as "working" for a title without a real
  run.

## Not applied

The detailed list of removed and deferred patches is in
[`docs/ARCHIVE.md`](ARCHIVE.md). In short:

- the old `dwproton` `ntoskrnl` backports that Wine 11.23 already contains;
- the 192-byte D3DMetal export and Apple D3DMetal hooks;
- the BDIH FIFO process-telemetry patch (no consumer here);
- IME, dbghelp, directory-object BOOLEAN and NIKKE `VersionService` candidates
  that no longer apply to 11.23;
- the CrossOver.app/D3DMetal binaries and custom-CA signed PE trees.

Media Foundation work and the Rosetta signal patches remain under evaluation
and are not part of any group.

## Attribution

- Proton (preferred source for new Wine patches): <https://github.com/valvesoftware/proton>
- ValveSoftware/wine (Proton's Wine fork): <https://github.com/ValveSoftware/wine>
- CodeWeavers CrossOver sources: <https://www.codeweavers.com/crossover/source>
- Dawn Wine dwproton: <https://dawn.wine/dawn-winery/dwproton>
- BDIH wine-build: <https://github.com/Bob-Ddong-Iri-Hoyo/wine-build>
- `riverfog7/macports-wine`: <https://github.com/riverfog7/macports-wine>

See `NOTICE.md` for licensing details.
