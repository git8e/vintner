# DXMT patches used by the CI build

These two files are byte-for-byte copies from
[`riverfog7/macports-wine`](https://github.com/riverfog7/macports-wine),
`emulators/wine-stable/files/` (last checked 2026-12, overlay version 11.8):

| file here | upstream file | what it does |
| --- | --- | --- |
| `0014-winemac-DXMT-export.diff` | `0014-winemac-DXMT-export.diff` | exports `macdrv_functions` from `winemac.so`; based on CrossOver hack 22435, adapted to WineHQ 11.x |
| `0015-winemetal-new-stub.diff` | `0015-winemetal-new-stub.diff` | adds the `winemetal.dll` stub module so DXMT's PE module can replace it |

`prepare-overlay.sh` installs them as `0900-winemac-DXMT-export.diff` and
`0901-winemetal-new-stub.diff` so they cannot collide with the numbered
CrossOver patches that already exist in the Gcenx Portfile.

Both patches were verified to apply cleanly to the `wine-11.23` source tree
(`patch -p1 --dry-run`, exit 0). The exported table is 80 bytes and matches
the `macdrv_functions_t` layout that DXMT 0.81 expects.

Keep the copies unchanged: any local edit makes results harder to compare with
the upstream overlay.

## Optional groups

The other directories are opt-in groups, selected with the comma-separated
`PATCH_EXTRAS` build variable:

| directory | contents |
| --- | --- |
| `anticheat/` | `1000`–`1006`: Rosetta page fix, KMDF stack (`wdfldr`/`wdf01000`/`wpprecorder`), frame-chain guard, HoYoProtect stubs |
| `performance/` | `1007`: msync |
| `game/` | `1100`–`1102`: HoYoPlay routing, Genshin args, Steam CEF args |

An empty `PATCH_EXTRAS` applies only `0014`/`0015` and produces the base
runtime. The groups are validated for WineHQ 11.23 `devel`; see
[`docs/PATCHES.md`](../../docs/PATCHES.md) for provenance and caveats.

Checksums of the vendored files:

```
ca9b67b2070055955a46a51a7f89f31aa1683f19f6a6405bf1a22421fd74359e  0014-winemac-DXMT-export.diff
0fbe67d14b757f8519ca80a52d57ae3650b686f0344605b6429624441d0ad277  0015-winemetal-new-stub.diff
```
