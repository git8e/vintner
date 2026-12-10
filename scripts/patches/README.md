# DXMT patches used by the CI build

These two files started from
[`riverfog7/macports-wine`](https://github.com/riverfog7/macports-wine),
`emulators/wine-stable/files/`, and were then ported to the WineHQ 11.23
`devel` tree used by Vintner:

| file here | upstream file | what it does |
| --- | --- | --- |
| `0014-winemac-DXMT-export.diff` | `0014-winemac-DXMT-export.diff` | exports `macdrv_functions` from `winemac.so`; the 80-byte table and 120-byte window snapshot match DXMT 0.81 |
| `0015-winemetal-new-stub.diff` | `0015-winemetal-new-stub.diff` | adds the `winemetal.dll` stub module so DXMT's PE module can replace it |

The upstream `0014` targets an older Wine/CrossOver tree. Its helper
`macdrv_client_surface_create()` no longer exists in Wine 11.23, and the
`macdrv_*` Cocoa types were renamed. The Vintner copy uses `WineWindow`,
`WineContentView`, `MTLDevice_id`, `WineMetalView` and `CAMetalLayer`, adds a
Wine 11.23 implementation of `macdrv_client_surface_create()`, and keeps the
DXMT ABI sizes fixed with compile-time assertions. `0015` also carries the
`configure` lines for Wine 11.23 instead of the older generated file.

`prepare-overlay.sh` installs them as `0900-winemac-DXMT-export.diff` and
`0901-winemetal-new-stub.diff` so they cannot collide with the numbered
CrossOver patches that already exist in the Gcenx Portfile.

Both patches apply with `patch -p1 --fuzz=0` to `wine-11.23`, and the modified
`winemac.drv` sources compile with the macOS x86_64 clang toolchain. The
exported table is 80 bytes and matches the `macdrv_functions_t` layout that
DXMT 0.81 expects.

If you change these files, update the checksums below and rebuild the base
runtime; the CI patch hash includes every file under `scripts/patches/`.

## Optional groups

The other directories are opt-in groups, selected with the comma-separated
`PATCH_EXTRAS` build variable:

| directory | contents |
| --- | --- |
| `anticheat/` | `1000`–`1004`, `1006`: Rosetta page fix, KMDF stack (`wdfldr`/`wdf01000`/`wpprecorder`), frame-chain guard, configure entries |
| `performance/` | `1007`: msync |
| `game/<program>/` | program patches ordered by `game/manifest`; the `game` selector applies all of them |

Program patches are no longer stored at the `game/` root. Each title has its own
directory (`hoyo/`, `hoyoplay/`, `genshin/`, `steam/`, `starrail/`,
`duet-night-abyss/`, `hololive/`), and
[`game/manifest`](game/manifest) defines the apply order. HoYoProtect (`1005`)
moved from `anticheat/` to `game/hoyo/` because it is a HoYoverse-specific
driver, not a general anti-cheat API. See
[`game/README.md`](game/README.md) for the per-program switches and risks.

An empty `PATCH_EXTRAS` applies only `0014`/`0015` and produces the base
runtime. The groups are validated for WineHQ 11.23 `devel`; see
[`docs/PATCHES.md`](../../docs/PATCHES.md) for provenance and caveats.

Checksums of the vendored files:

```
eb782fe7a1a8e7f0f428f215f75eb9cb9b019400362fb622482ced009b3156db  0014-winemac-DXMT-export.diff
9f691aaa2a33e3631c212709093526c204ce59be4965b87ab18fab8849a67746  0015-winemetal-new-stub.diff
```
