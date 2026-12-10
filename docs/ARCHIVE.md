# Rejected and deferred patches

This page records work that was collected but is **not** part of the active
patch tree. It exists so the decision is reproducible and so an old patch is
not rediscovered later without context. Active patches are listed in
[PATCHES.md](PATCHES.md) and `patches/catalog.json`.

## Removed from the tree

| Item | Origin | Reason | Replacement |
| --- | --- | --- | --- |
| `WdfVersionBind` / `WdfDriverMini` function-table patches | Older Dawn Winery `_dw` | The old loader emulated a private function table. Dawn reverted it in `b73b44bf`, `915f1ae7` and `862497d9`. | `1001`–`1003` use the current `wdfldr.sys` / `wdf01000.sys` / `wpprecorder.sys` stack. |
| 192-byte `macdrv_functions` export and `d3dmetal.c` | CrossOver 26.3.0 | Apple D3DMetal ABI; the binary is proprietary and Vintner ships DXMT. | The 80-byte DXMT export in `0014`. |
| `macos/0005`, `macos/0006` D3DMetal hooks | BDIH `wine-build` | D3DMetal-only and incompatible with the DXMT path. | DXMT `winemetal` integration. |
| Old launcher/game patches at the `game/` root | Earlier Vintner tree | Mixed unrelated programs in one flat group, making review and replacement hard. | `patches/game/<program>/` plus `game/manifest`. |

## Deferred candidates

These were inspected, but they do not meet the current adoption bar. They may be
revisited after a rebase and a concrete test case.

| Item | Origin | Why deferred |
| --- | --- | --- |
| `common/0001-server-bdih-process-telemetry.patch` | BDIH `wine-build` | The FIFO telemetry has no consumer in Vintner and adds a launcher-specific server path. |
| `macos/0011` imm32 IME routing | BDIH `wine-build` | Does not apply to Wine 11.23; the Cocoa input path changed. |
| `steam/0014` dbghelp DWARF divide-by-zero guard | BDIH `wine-build` | General crash-dump hardening, not required by the runtime; patch no longer applies to 11.23. |
| `steam/0015` ntdll directory-object BOOLEAN wrapper | BDIH `wine-build` | CrossOver 26.1 compatibility fix; does not apply to 11.23 and is not needed for the base runtime. |
| `dwproton/0003`–`0019` ntoskrnl series | BDIH `wine-build` | Most APIs are present in 11.23 or the old context no longer applies; the current KMDF stack supersedes this approach. |
| `macos/0012` Vulkan portability enumeration | BDIH `wine-build` | Already carried by the Gcenx overlay as `0001-win32u-Enable-host-Vulkan-portability-enumeration.diff`; copying it again would duplicate the patch. |
| `macos/0014` winbase `wcsncpy` poison guard | BDIH `wine-build` | Applies to 11.23, but the validated winemac build did not need it. Keep it as a build-fix candidate if a libc++ module fails. |
| Dawn `55e8e141` server session move | Dawn Winery `_dw` | Large server-protocol change; does not apply to 11.23 and is Hololive-specific. |
| Dawn `c59907b8` `VersionService` (NIKKE) | Dawn Winery `_dw` | Does not apply to 11.23; needs a rebase before evaluation. |
| Dawn `3b9684ac` winecrt0 `movdqu` | Dawn Winery `_dw` | Does not apply; the affected setjmp code changed in 11.23. |
| Dawn `dawn-signed` custom-CA builds | Dawn Winery | Security-sensitive signature bypass and a third-party trust root; not a clean Wine fix. |

## Not distributed

- **CrossOver.app and D3DMetal** are proprietary. Vintner only consumes the
  LGPL Wine source drop published by CodeWeavers.
- **Apple Game Porting Toolkit** is not a dependency. The `crossover` flavor
  builds Wine sources only.
- **Custom-signed PE trees** are not used, because they require trusting a
  third-party CA.

## How to revisit an item

1. Rebase the exact diff onto WineHQ 11.23 and record the source commit.
2. Test with `patch -p1 --fuzz=0`.
3. Compile the affected source files.
4. Decide the scope: base, general optional group, or one program.
5. Add it to `catalog.json` (and `game/manifest` for program patches) and
   remove it from this page.
