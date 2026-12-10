# Patch set

Vintner applies patches in three layers:

1. the upstream Gcenx MacPorts recipe and its own patches;
2. `0900-winemac-DXMT-export.diff` and `0901-winemetal-new-stub.diff`, which
   the DXMT runtime needs;
3. optional patch groups selected at build time.

The base build (empty `PATCH_EXTRAS`) contains layers 1 and 2 only. It does not
contain anti-cheat, msync or game-specific code. It is not an unmodified
upstream build: the Gcenx recipe and the two DXMT patches remain, because the
runtime cannot be built or use DXMT without them. The optional groups exist
only for the WineHQ 11.23 `devel` tree; requesting one for `staging`, `stable`
or `crossover` fails instead of producing a mislabeled runtime.

## Trusted upstream sources

The preferred source for a new general Wine patch is the Wine fork used by
Proton: <https://github.com/ValveSoftware/wine>, the `wine` submodule of
<https://github.com/valvesoftware/proton>. The reference point is Proton 11.0-3,
branch `proton_11.0`, commit
`957ac7cfa4f533fe995b3cccdddf9646b25f16f0`.

Proton runs a large set of games without per-game configuration. That is why
the base runtime is the default and the optional groups below are compatibility
experiments, not prerequisites. The Proton Wine fork targets Linux; a patch
adopted from it must be rebased onto WineHQ 11.23 and checked on macOS before it
enters an optional group. The exact adopted diff is vendored under
`scripts/patches/` with the upstream commit in its header.

### Dawn Winery (game-specific reference)

<https://dawn.wine/dawn-winery> is a Linux/Proton community that maintains a
large anime-game patch set. Its `wine-dwproton` `_dw` branch is useful as a
per-game reference, not as a macOS base. The reference tag is
`dwproton-11.0-18` (commit `c3f38661`), and the `1001`-`1004` patches here came
from the older `dwproton-11.0-4` (commit `466b7879`).

Dawn's own `dwproton` README says that, as of Wine 11.19, most of its
compatibility patches have been upstreamed or already ship in other Proton
forks. That is further evidence for starting from the base build. Its current
`wdfldr`/`wdf01000`/`wpprecorder` stack replaces the earlier `WdfVersionBind`
approach; `1001`-`1003` now use that stack, rebased onto WineHQ 11.23. The
`dawn-signed` project signs Windows PE binaries with a custom root CA to satisfy
`wintrust`; Vintner does not adopt that approach because it is a
security-sensitive workaround, not a clean Wine fix.

See `vendor/dawn/README.md` for the candidate commits and the adoption policy.
Most `_dw` work is `winex11`/`winewayland`, SteamOS or DXVK-specific and does
not map onto `winemac`.

## Selecting groups

The workflow input is a comma-separated list:

```text
extras = ""                              # base runtime
extras = "anticheat"                     # anti-cheat / kernel-driver APIs
extras = "performance"                   # msync
extras = "game"                          # HoYoPlay routing + Steam CEF args
extras = "anticheat,performance,game"    # all optional groups
```

Locally, set `PATCH_EXTRAS` for `prepare-overlay.sh`, `package.sh` and
`verify.sh`. The groups are applied in numeric order regardless of the order in
the input; release tags list them alphabetically:

```text
wine-11.23-devel-dxmt-0.81
wine-11.23-devel-anticheat-dxmt-0.81
wine-11.23-devel-anticheat-game-performance-dxmt-0.81
```

## Base patches

| Patch | Source | Purpose |
| --- | --- | --- |
| `0014-winemac-DXMT-export.diff` | CodeWeavers CrossOver 26.3.0 (hack 22435), via `riverfog7/macports-wine`; ported to WineHQ 11.23 | Export the 80-byte `macdrv_functions` table from `winemac.so` so DXMT can create Metal views |
| `0015-winemetal-new-stub.diff` | `riverfog7/macports-wine`; `configure` regenerated for WineHQ 11.23 | Add the `winemetal.dll` stub module that DXMT's PE module replaces |

`0014` and `0015` are installed as `0900` and `0901` so they cannot collide with
the numbered CrossOver patches already in the Gcenx Portfile.

## `anticheat` group

These patches supply kernel-driver and anti-cheat APIs that Wine does not
implement. They do not bypass checks; the game and its server still decide
whether the runtime is accepted. This group predates the Proton reference and
is experimental, not a required part of the base runtime.

| Patch | Source | Purpose |
| --- | --- | --- |
| `1000-ntdll-CW-HACK-18947.diff` | CodeWeavers CrossOver 26.3.0 | Invalidate Rosetta's translated code after another process writes to an executable page |
| `1001-wdfldr-Add-KMDF-library-loader.patch` | Dawn Winery `_dw` commits `1f430f1c` + `03cacd05` | Add `wdfldr.sys`: KMDF component loader, `WdfRegisterLibrary`, `WdfVersionBind` |
| `1002-wdf01000-Add-KMDF-stub.patch` | Dawn Winery `_dw` commit `52a939ef` | Add `wdf01000.sys`, the KMDF stub and service registration in `wine.inf` |
| `1003-wpprecorder-Add-stub.patch` | Dawn Winery `_dw` commit `612f4dbc` | Add the `wpprecorder.sys` stub library |
| `1004-ntdll-Stop-unwinding-on-access-violation.patch` | Dawn Wine `dwproton-11.0-4` | Stop `RtlWalkFrameChain` on an access violation instead of crashing |
| `1005-hoyoprotect-service-and-device-stubs.patch` | BDIH `wine-build` | Present a working `\Device\HoYoProtect` handle, `DeviceIoControl` result, service and driver load |
| `1006-configure-wdf-drivers.patch` | Vintner | Add the three KMDF modules to the generated `configure` so they are built |

`1001`–`1003` provide the KMDF loader path used by kernel drivers such as
HoYoProtect, Denuvo Anti-Cheat and SteelSeries. `wdf01000.sys` is registered as
the `Wdf01000` service; `wdfldr.sys` loads it through
`\Registry\Machine\System\CurrentControlSet\Control\Wdf\Kmdf`. `1004` covers
anti-cheat and obfuscated code that walks a corrupted stack. `1005` covers the
HoYoProtect initialisation path. `1000` fixes code writes that Rosetta
otherwise ignores.

`1001`–`1003` replace the earlier `WdfVersionBind`/function-table patches.
Dawn reverted that approach in `b73b44bf`, `915f1ae7` and `862497d9`; do not
re-add the old files on top of the new stack.

`1006` is needed because MacPorts does not run `autoconf`: it patches the
generated `configure` script directly. `verify.sh` fails an `anticheat` build
if `wdfldr.sys`, `wdf01000.sys` or `wpprecorder.sys` is missing, or if the
`Wdf01000` service is not registered. A base build must contain none of them.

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

These patches are game-launcher specific and are therefore off by default. They
are rebased onto Wine 11.23 and apply cleanly after the `anticheat` and
`performance` groups. They are BDIH-specific helpers, not Proton patches, and
the base runtime does not need them.

| Patch | Source | Purpose |
| --- | --- | --- |
| `1100-kernelbase-hoyoplay-routing.patch` | BDIH `hoyo/0007` (already includes `0008`) | Route HoYoPlay child processes through an external stub and report their PIDs |
| `1101-kernelbase-genshin-launch-args.patch` | BDIH `hoyo/0010` | Append configured Genshin launch arguments and refine the process matching |
| `1102-kernelbase-steamwebhelper-args.patch` | BDIH `steam/0012` | Default `steamwebhelper.exe` to `--no-sandbox --in-process-gpu --disable-gpu` |

`1100` writes a `.pid` report and uses `WINE_HOYO_STUB_*` environment variables;
the default ZZZ target is `C:\windows\system32\steam.exe`. It can terminate the
parent process when configured to do so. `1102` honours
`WINE_STEAMWEBHELPER_ARGS` and skips crashpad/host-resolver children. These are
launcher compatibility helpers, not anti-cheat bypasses. A game that works
without them should use the base or `anticheat` build instead.

`1101` and `1102` depend on `1100`; do not cherry-pick them into a tree that
does not have the HoYoPlay routing declarations.

## Not applied

These are already merged in Wine 11.23 or obsolete, so re-applying them would
create duplicate definitions or build failures:

- the 16 `dwproton` `ntoskrnl` em-backports (`PsGetProcessSessionId`,
  `PsGetProcessPeb`, `KeRegisterBugCheckCallback`, `MmGetPhysicalMemoryRanges`,
  and the rest);
- `KeGetCurrentIrql` and `KeCapturePersistentThreadState` stubs;
- the CodeWeavers `24945`/`25719` executable-page toggles, which 11.23
  implements through `is_write_exec_fault()`;
- FNDISI (`WineHQ bug 56441`, fixed by macOS Sequoia);
- CET NOP handling (`20186`, an older macOS issue);
- `ROSETTA_X87_PATH` (superseded by the x87 sidecar projects);
- `WINE_DISABLE_NX_COMPAT` (macOS 26 only);
- `WINEDLLPATH_PREPEND` and the 192-byte `macdrv_functions_t` D3DMetal export,
  which do not match DXMT 0.81's 80-byte table.

The HoYo network compatibility patches, the Media Foundation patches and the
optional Rosetta signal patches are still under evaluation and are not part of
any group yet.

## Attribution

- Proton (preferred source for new Wine patches): <https://github.com/valvesoftware/proton>
- ValveSoftware/wine (Proton's Wine fork): <https://github.com/ValveSoftware/wine>
- CodeWeavers CrossOver sources: <https://www.codeweavers.com/crossover/source>
- Dawn Wine dwproton: <https://dawn.wine/dawn-winery/dwproton>
- BDIH wine-build: <https://github.com/Bob-Ddong-Iri-Hoyo/wine-build>
- `riverfog7/macports-wine`: <https://github.com/riverfog7/macports-wine>

See `NOTICE.md` for licensing details.
