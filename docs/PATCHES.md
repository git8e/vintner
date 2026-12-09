# Patch set

Vintner applies patches in three layers:

1. the upstream Gcenx MacPorts recipe and its own patches;
2. `0900-winemac-DXMT-export.diff` and `0901-winemetal-new-stub.diff`, which
   the DXMT runtime needs;
3. the `11.23` compatibility tier described here.

The compatibility tier is currently applied to the `devel` flavor only. The
`staging` flavor overlays its own patch set on the same files and has not been
validated with this tier yet; `stable` (Wine 11.0) needs a different set
because most of the kernel-driver work below is not upstream there.

## Applied patches

| Patch | Source | Purpose |
| --- | --- | --- |
| `1000-ntdll-CW-HACK-18947.diff` | CodeWeavers CrossOver 26.3.0 | Invalidate Rosetta's translated code after another process writes to an executable page |
| `1001-wdfldr-Add-stub-dll.patch` | Dawn Wine `dwproton-11.0-4` | Add the `wdfldr.sys` module (KMDF driver loader) |
| `1002-wdfldr-Semi-implement-WdfVersionBind.patch` | Dawn Wine `dwproton-11.0-4` | Bind a KMDF driver to a function table |
| `1003-wdfldr-Populate-function-table.patch` | Dawn Wine `dwproton-11.0-4` | Populate the `WdfDriverMiniDrv` table used by drivers |
| `1004-ntdll-Stop-unwinding-on-access-violation.patch` | Dawn Wine `dwproton-11.0-4` | Stop `RtlWalkFrameChain` on an access violation instead of crashing |
| `1005-hoyoprotect-service-and-device-stubs.patch` | BDIH `wine-build` | Present a working `\Device\HoYoProtect` handle, `DeviceIoControl` result, service and driver load |
| `1006-configure-wdfldr.patch` | Vintner | Add `dlls/wdfldr.sys` to the generated `configure` so the new module is built |
| `1007-msync.patch` | CodeWeavers CrossOver 26.3.0, rebased via BDIH | Mach-semaphore fast synchronization in `ntdll` and `wineserver` |

`1001`–`1003` import `wdfldr.sys`, which kernel drivers such as HoYoProtect,
Denuvo Anti-Cheat and SteelSeries load. `1004` covers anti-cheat and
obfuscated code that walks a corrupted stack. `1005` covers the HoYoProtect
initialisation path. `1000` fixes code writes that Rosetta otherwise ignores.
`1007` replaces wineserver round-trips for events, mutexes and semaphores with
shared-memory Mach primitives.

msync is compiled in but **inactive by default**. The launcher (or the user)
must start both the client and `wineserver` with `WINEMSYNC=1`; otherwise Wine
uses the normal server path. This keeps the default runtime behaviour
unchanged and lets the new path be validated separately.

These patches do not bypass anti-cheat checks; they only supply APIs that Wine
does not implement. Whether a game accepts the runtime is decided by the game
and its server.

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

The Steam CEF arguments, the HoYoPlay routing patches and the optional Rosetta
signal patches are tracked separately and are not part of this tier.

## Attribution

- CodeWeavers CrossOver sources: <https://www.codeweavers.com/crossover/source>
- Dawn Wine dwproton: <https://dawn.wine/dawn-winery/dwproton>
- BDIH wine-build: <https://github.com/Bob-Ddong-Iri-Hoyo/wine-build>

See `NOTICE.md` for licensing details.
