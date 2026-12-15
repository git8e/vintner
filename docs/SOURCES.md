# Data-source inventory

Vintner collects Wine changes from several upstream projects. This page is the
single inventory of those sources: what each one is good for, which revision is
pinned, what is adopted, and what is deliberately not adopted. The active patch
catalog is [patches/catalog.json](../patches/catalog.json);
rejected and deferred items are listed in [ARCHIVE.md](ARCHIVE.md).

## Evaluation rules

A source is useful, but it is not automatically safe to merge. A patch enters
the active tree only when all of the following are true:

1. it has a clear provenance (project, branch/tag or commit);
2. it applies to the WineHQ 11.23 `devel` tree used by the optional groups;
3. the affected sources compile with the macOS x86_64 toolchain;
4. its scope is understood: base platform, general compatibility, anti-cheat,
   performance, or one named program;
5. its license permits redistribution of the patch and of the resulting
   binaries;
6. it does not require a proprietary runtime (CrossOver.app, D3DMetal) or a
   third-party trust root.

A patch that only applies to an older Wine version, or whose scope is not
clear, is recorded in `ARCHIVE.md` instead of being silently dropped.

## Source inventory

| ID | Source | Pin / reference | License | Role in Vintner |
| --- | --- | --- | --- | --- |
| `winehq` | [WineHQ](https://gitlab.winehq.org/wine/wine) / `wine-mirror/wine` | devel/staging 11.23; stable 11.0 | LGPL-2.1-or-later | Upstream source for every artifact. |
| `gcenx` | [Gcenx/macports-wine](https://github.com/Gcenx/macports-wine) | commit `7d18e12a` in `vendor/macports-wine` | Recipe; Wine patches are LGPL | macOS build recipe, dependency set, Vulkan portability and Rosetta patches. |
| `crossover` | [CodeWeavers source drop](https://media.codeweavers.com/pub/crossover/source/) | 26.3.0 | Wine code LGPL; CrossOver.app/D3DMetal proprietary | Source of the macOS integration patch `0014`, hack 18947 and msync. Only the Wine-side code is used. |
| `dxmt` | [3Shain/dxmt](https://github.com/3Shain/dxmt) | 0.81, downloaded at build time | MIT through 0.80; LGPL-2.1-or-later from 0.81 | D3D10/11/12 translation layer baked into the runtime. |
| `proton` | [ValveSoftware/wine](https://github.com/ValveSoftware/wine) | Proton 11.0-3, `proton_11.0`, `957ac7cf` | LGPL-2.1-or-later | Trusted reference for new general Wine fixes. No full fork is vendored. |
| `dawn` | [Dawn Winery wine-dwproton](https://dawn.wine/dawn-winery/wine-dwproton) | `dwproton-11.0-18` (`c3f38661`), `_dw` branch | LGPL-2.1-or-later | KMDF anti-cheat stack and per-game compatibility references. |
| `bdih` | [Bob-Ddong-Iri-Hoyo/wine-build](https://github.com/Bob-Ddong-Iri-Hoyo/wine-build) | `winehq-11.11` patch tree, checked 2026-12 | Repository MIT; Wine code LGPL | HoYoProtect, HoYo network workarounds and launcher-specific patches. |
| `riverfog7` | [riverfog7/macports-wine](https://github.com/riverfog7/macports-wine) | `emulators/wine-stable/files/` | Wine patches LGPL | Original 80-byte DXMT `winemac` export and `winemetal` stub; ported to 11.23. |
| `gptk` | Apple Game Porting Toolkit / D3DMetal | not used | proprietary | Explicitly excluded; Vintner uses DXMT. |

## What is adopted

### Base layer

- `0014-winemac-DXMT-export.diff` — from `riverfog7`, originally CrossOver hack
  22435. Ported to Wine 11.23: the 80-byte `macdrv_functions` ABI and the
  120-byte DXMT window snapshot are preserved, but the implementation uses
  `WineWindow`, `WineContentView`, `MTLDevice_id`, `WineMetalView`,
  `CAMetalLayer` and a Wine 11.23 `macdrv_client_surface_create()` helper.
  The client surface is refreshed from `macdrv_WindowPosChanged()` so DXMT
  follows in-game resolution changes instead of keeping the initial view size.
- `0015-winemetal-new-stub.diff` — from `riverfog7`, with the `configure` hunk
  regenerated for Wine 11.23.
- `0016-winecoreaudio-follow-default-output.diff` — Vintner implementation of
  always-on default-output following inside `winecoreaudio.drv`; no environment
  flag or injected helper dylib. `0022` adds its polling fallback.
- `0017-winemac-native-app-icon.diff` — Vintner implementation of the macOS
  icon treatment and early Dock publish inside `winemac.drv`; no helper dylib
  is linked or bundled.
- `0018-imm32-ime-caret-position.diff` — backport of Wine merge request
  [!12077](https://gitlab.winehq.org/wine/wine/-/merge_requests/12077)
  (Masahito Suzuki). The `winex11` hunk is omitted; the `imm32` series is
  unchanged apart from the 11.23 context. It gives `winemac` the composition
  caret, the `IMR_QUERYCHARPOSITION` answer, or the built-in IME UI window
  rectangle so the macOS candidate window does not fall back to the screen's
  top-left. `0021` supplies the bottom-center (~5/6 height) fallback when no
  composition rectangle is reported.

### DXMT layer

- `patches/dxmt/0001-fps-unlock.diff` — Vintner's in-process Genshin frame-rate
  worker, compiled into DXMT's `d3d11.dll`. It is inert unless the launcher sets
  `HK4E_FPS_UNLOCK=1` for the game process. The worker scans the game's
  `il2cpp` section, follows the same branch chain as the old helper, and updates
  the writable frame-rate slot from inside the process; it does not use
  `OpenProcess` or `WriteProcessMemory`. DXMT 0.81 is LGPL-2.1-or-later, so the
  patched build is source-distributed through this patch.

### Anti-cheat layer

- `1000` — CrossOver 26.3.0 `ntdll` Rosetta/executable-page fix.
- `1001`–`1003` — Dawn `_dw` `wdfldr.sys`, `wdf01000.sys` and
  `wpprecorder.sys`, rebased onto 11.23. These replace the old
  `WdfVersionBind`/function-table approach.
- `1004` — Dawn `dwproton-11.0-4` access-violation unwind guard.
- `1006` — Vintner-generated `configure` entries for the three KMDF modules.

### Performance layer

- `1007` — CrossOver 26.3.0 msync, forward-ported by the BDIH patch set and
  rebased onto 11.23. It remains experimental and runtime opt-in.

### Program layer

Program-specific patches live under `patches/game/<program>/` and are
ordered by `patches/game/manifest`. The `game` build group applies the
whole set; each patch is normally gated by an executable name and/or an
environment variable, so it does not change unrelated programs.

| Program directory | Patch | Source | Runtime switch |
| --- | --- | --- | --- |
| `hoyo/` | HoYoProtect service/device stubs | BDIH `hoyo/0015` | always on with the group |
| `hoyoplay/` | HoYoPlay child-process routing | BDIH `hoyo/0007+0008` | `WINE_HOYO_*` variables |
| `genshin/` | Genshin launch arguments | BDIH `hoyo/0010` | `WINE_HOYO_GENSHIN_ARGS` |
| `steam/` | Steam CEF argument baseline | BDIH `steam/0012` | `WINE_STEAMWEBHELPER_ARGS` |
| `hoyo/` | curl timeout repair | BDIH `hoyo/0001` (Dawn `d213e972`) | `WINE_ENABLE_TIMEOUT_FIX=1` |
| `hoyo/` | startup disconnect gate | BDIH `hoyo/0009` | `WINE_ENABLE_DISCONNECT=1`, `WINE_HOYO_DISCONNECT_SECONDS` |
| `starrail/` | catalog API stubs | Dawn `46f09637` | disable with `WINE_DISABLE_CRYPTSTUB=1` |
| `duet-night-abyss/` | dispatcher int3 stubs | Dawn `4d4e006f` | `PROTON_ENABLE_INT3_HACK=1` or the executable name |
| `hololive/` | `SystemStartOptions=NOEXECUTE=OPTIN` | Dawn `eafb9319` | always on with the group |

The program patches are experimental. They are included because they are
reproducible, apply cleanly and compile, not because every title has been
validated end-to-end on macOS. See [patches/game/README.md](../patches/game/README.md)
for the exact scope and risks.

## Data cleaning decisions

- Old `WdfVersionBind` and `WdfDriverMini` function-table patches were removed;
  the current KMDF stack replaces them.
- The 192-byte D3DMetal export and `d3dmetal.c` were removed. They target Apple
  D3DMetal, not DXMT, and would be dead code in this project.
- BDIH's BDIH-specific process telemetry was not adopted: Vintner does not ship
  the BDIH launcher and the FIFO protocol has no consumer here.
- Patches that no longer apply to 11.23 (IME routing, dbghelp DWARF guard,
  directory-object BOOLEAN wrapper, NIKKE `VersionService`, server session
  move) are recorded as deferred, not patched with fuzz.
- Duplicate Vulkan portability work already present in the Gcenx overlay was not
  copied again.
- Program patches were moved out of the generic `game` directory root into
  per-program directories; the manifest preserves the dependency order
  (HoYoPlay before Genshin, HoYo timeout before disconnect gate).

## Adding a source

1. Add an entry to the table above with project, pin, license and intended scope.
2. Test the exact patch against a clean Wine 11.23 tree with
   `patch -p1 --fuzz=0`.
3. Compile every affected source file locally or in CI.
4. Put base/platform work at the patch root, general work in
   `anticheat/`/`performance/`, and program-specific work in
   `game/<program>/`.
5. Add the patch to `patches/catalog.json` and, for `game`, to
   `patches/game/manifest`.
6. Run `python3 scripts/check-catalog.py`.
7. Update the release notes and `NOTICE.md` when the source or license requires
   attribution.
