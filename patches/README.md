# Patch data

This directory contains the patch files themselves, not the build scripts.
`scripts/prepare-overlay.sh`, `scripts/package.sh` and `scripts/verify.sh`
read the patch tree; `scripts/check-catalog.py` keeps
[`catalog.json`](catalog.json) in sync with it. The human-readable patch
documentation is [`docs/PATCHES.md`](../docs/PATCHES.md).

## Layout

| Path | Role |
| --- | --- |
| `base/` | Required platform and DXMT integration; applied to every build. |
| `anticheat/` | General anti-cheat and kernel-driver compatibility, opt-in. |
| `performance/` | General performance features, opt-in. |
| `game/` | Program-specific patches, opt-in; apply order in `game/manifest`. |
| `catalog.json` | Machine-readable inventory of every active patch. |

The base group is applied first, followed by the optional groups in the fixed
order `anticheat`, `performance`, `game`. Groups are selected with the
comma-separated `PATCH_EXTRAS` build variable; an empty value produces the base
runtime.

## Base patches

The two DXMT base files started from
[`riverfog7/macports-wine`](https://github.com/riverfog7/macports-wine),
`emulators/wine-stable/files/`, and were ported to the WineHQ 11.23 `devel`
tree used by Vintner. Several Vintner-owned patches add native macOS
integration:

| File | Source | What it does |
| --- | --- | --- |
| `base/0014-winemac-DXMT-export.diff` | `riverfog7/macports-wine` | Exports `macdrv_functions` from `winemac.so`; the 80-byte table and 120-byte window snapshot match DXMT 0.81. |
| `base/0015-winemetal-new-stub.diff` | `riverfog7/macports-wine` | Adds the `winemetal.dll` stub module that DXMT's PE module replaces. |
| `base/0016-winecoreaudio-follow-default-output.diff` | Vintner | Always follows the macOS default output device for active shared-mode render streams; no environment flag. |
| `base/0017-winemac-native-app-icon.diff` | Vintner | Applies the macOS squircle template in `winemac.drv` and optionally publishes/bounces the Dock tile early. |
| `base/0018-imm32-ime-caret-position.diff` | WineHQ | Backports Wine MR !12077 so the macOS IME candidate window follows the composition caret. |
| `base/0020-winemac-launch-bounce.diff` | Vintner | Publishes the per-game bundle tile when the matching game process starts and keeps the old 0.9 s bounce cadence until a real Wine window appears; no forced activation. |
| `base/0021-winemac-ime-fallback.diff` | Vintner | Falls back to bottom center (~5/6 height) of the focused window for the IME candidate rectangle when the app reports none. |
| `base/0022-winecoreaudio-default-output-poll.diff` | Vintner | Polls the default output device as an always-on fallback for CoreAudio notifications. |
| `base/0023-loader-early-dock-tile.diff` | Vintner | Makes the matching game process a foreground application in the Wine loader (`bin/wine`, built from `tools/wine/wine.c` in Wine 11.23), so the Dock tile appears at process start. |

The upstream `0014` targets an older Wine/CrossOver tree. Its helper
`macdrv_client_surface_create()` no longer exists in Wine 11.23, and the
`macdrv_*` Cocoa types were renamed. The Vintner copy uses `WineWindow`,
`WineContentView`, `MTLDevice_id`, `WineMetalView` and `CAMetalLayer`, adds a
Wine 11.23 implementation of `macdrv_client_surface_create()`, and keeps the
DXMT ABI sizes fixed with compile-time assertions. `0015` carries the
`configure` lines for Wine 11.23 instead of the older generated file.

`0016` and its `0022` poll fallback are always active when compiled in; there is
no environment flag or injected AudioToolbox shim. `0017` is always active for
application icons. Launchers that want early Dock feedback set
`WHISKY_DOCK_BOUNCE=1`, `WHISKY_DOCK_GAME=<game.exe>`, and optionally
`WHISKY_DOCK_CLAIM=<unique-file>`; they can then stop launching a separate
beacon app. `0023` patches the installed `bin/wine` loader (`tools/wine/wine.c`
in Wine 11.23, plus the in-tree `loader/main.c`) to publish the tile even before
`winemac.drv` loads, and `0020` takes over the same tile, bounces it every 0.9 s
until a real visible window appears, and never forces foreground activation.
`0021` places an unknown IME composition rectangle near the bottom center of the
focused window (about 5/6 of its height) instead of the screen origin.

`prepare-overlay.sh` installs the base patches as `0900`–`0908` so they cannot
collide with the numbered CrossOver patches that already exist in the Gcenx
Portfile. `0905` is the IME fallback, `0906` the per-game bounce, `0907` the
CoreAudio poll, and `0908` the loader-level early tile.

All nine base patches apply with `patch -p1 --fuzz=0` to `wine-11.23`. The modified
`winemac.so` and `winecoreaudio.so` compile in a Wine 11.23 x86_64 build. The
`0017`/`0020` Dock path was exercised with a clean prefix: the claim file was
created and the Wine app process registered as a foreground application. The
icon-template block was rendered with a synthetic input. Output-device
switching, the visual result of the template and the full multi-process
single-tile path still need a running-process test before a runtime can
advertise both features. The exported table is 80 bytes and matches the
`macdrv_functions_t` layout that DXMT 0.81 expects.

If you change these files, update the checksums below and rebuild the base
runtime; the CI patch hash includes every file under `patches/`.

## Optional groups

| Directory | Contents |
| --- | --- |
| `anticheat/` | `1000`–`1004`, `1006`: Rosetta page fix, KMDF stack (`wdfldr`/`wdf01000`/`wpprecorder`), frame-chain guard, configure entries |
| `performance/` | `1007`: msync |
| `game/<program>/` | Program patches ordered by `game/manifest`; the `game` selector applies all of them |

Program patches are not stored at the `game/` root. Each title has its own
directory (`hoyo/`, `hoyoplay/`, `genshin/`, `steam/`, `starrail/`,
`duet-night-abyss/`, `hololive/`), and [`game/manifest`](game/manifest) defines
the apply order. HoYoProtect (`1005`) lives in `game/hoyo/` because it is a
HoYoverse-specific driver, not a general anti-cheat API. See
[`game/README.md`](game/README.md) for per-program switches and risks.

## Checksums

```
d1b1df9b0d7af6aea14c6e9a49baa616c7edadd11f4f26132bbd137e5061f66b  base/0014-winemac-DXMT-export.diff
9f691aaa2a33e3631c212709093526c204ce59be4965b87ab18fab8849a67746  base/0015-winemetal-new-stub.diff
9d7f15bf38c94ef485d84892f4a97f45ee8c57964504c81c56e4ba69512cc4b7  base/0016-winecoreaudio-follow-default-output.diff
aed54382a27e4e5267c56fdbb59b0079fcdadf8c944aa9dc9ae7291e7be3b6d7  base/0017-winemac-native-app-icon.diff
0f7a733f126892f139b2aed5eea327c07f6ac7961a6c63394c87e38a74561fce  base/0018-imm32-ime-caret-position.diff
8c68978ff2a70e41f4cfd43216ab97d81d0226ac78e0a6b8d7d1297cb90e5dda  base/0020-winemac-launch-bounce.diff
6e2afce4e62d980d0ce9ce246cb832e7ccd73bbdd1f5fd929d90cd53d4a80b46  base/0021-winemac-ime-fallback.diff
e53417b01c46e36dbb0fdab77dcd39c4447fe569d28146391b916c18ca0398ea  base/0022-winecoreaudio-default-output-poll.diff
723964dd293b3db68e5bd8d1d6c292bca49e2c656e4088ffb270ef9072393a6e  base/0023-loader-early-dock-tile.diff
```
