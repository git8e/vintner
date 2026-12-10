# Program-specific patches

This directory contains compatibility work for named programs. The patches are
**not** general Wine improvements and are disabled unless the `game` build group
is selected. The base runtime is the recommended artifact.

Each program has its own subdirectory so a patch can be reviewed, replaced or
removed without touching unrelated titles. The apply order is explicit in
[`manifest`](manifest); dependencies are listed below.

## Programs

| Directory | Scope | Patch | Runtime switch / risk |
| --- | --- | --- | --- |
| `hoyoplay/` | HoYoPlay launcher process routing | `1100` | `WINE_HOYO_*` variables; requires a separate game prefix in practice. |
| `genshin/` | Genshin Impact / YuanShen launch arguments | `1101` | `WINE_HOYO_GENSHIN_ARGS`; apply after `hoyoplay/1100`. |
| `steam/` | Steam CEF helper arguments | `1102` | `WINE_STEAMWEBHELPER_ARGS`; useful for Steam's embedded browser. |
| `hoyo/` | HoYoProtect service/device stubs | `1005` | Always active with the group; fakes a driver for HoYoverse titles. |
| `hoyo/` | curl request timeout repair | `1200` | `WINE_ENABLE_TIMEOUT_FIX=1`; heap-walk hack for Genshin/ZZZ. |
| `hoyo/` | startup disconnect gate | `1201` | `WINE_ENABLE_DISCONNECT=1`, optional `WINE_HOYO_DISCONNECT_SECONDS`; apply after `1200`. |
| `starrail/` | Star Rail catalog API stubs | `1210` | Disable with `WINE_DISABLE_CRYPTSTUB=1`; only `StarRail.exe` takes the shortcut. |
| `duet-night-abyss/` | dispatcher int3 stubs | `1220` | `Endfield.exe` / `EM-Win64-Shipping.exe` or `PROTON_ENABLE_INT3_HACK=1`. |
| `hololive/` | `SystemStartOptions=NOEXECUTE=OPTIN` | `1230` | Global registry value; motivated by Hololive Dreams. |

## Apply order and dependencies

`manifest` is the source of truth. The order is:

1. `hoyo/1005`, then the three launcher patches (`1100`, `1101`, `1102`);
2. the HoYo network workarounds (`1200`, `1201`);
3. the title-specific catalog/dispatcher patches (`1210`, `1220`);
4. the `wine.inf` registry value (`1230`).

`genshin/1101` depends on the routing helper added by `hoyoplay/1100`, so the
manifest must keep `1100` first. `hoyo/1201` is applied after `hoyo/1200`
because it touches the same `ws2_32/socket.c` region.

## Safety notes

- The patches are executable-name gated where possible. `1005` and `1230` are
  broader; they are still only compiled into a `game` build.
- `1200` walks the process heap and writes a fixed offset. It only runs when
  the environment variable is set and the image name matches a HoYo title.
- `1220` returns an `int3` stub for two dispatcher exports. It is opt-in for
  this reason.
- `1230` changes a system-wide Wine registry value. It is included because the
  target title expects `NOEXECUTE=OPTIN`, but it is not part of the base build.
- None of these patches has been validated end-to-end against every game
  version. Treat a `game` build as an experimental compatibility image.

## Adding a program

1. Create `game/<program>/` and add the patch with a numeric prefix.
2. Add the relative path to `manifest` at the correct dependency point.
3. Add an entry to `scripts/patches/catalog.json`.
4. Run `python3 scripts/check-catalog.py`.
5. Verify `patch -p1 --fuzz=0` on a clean Wine 11.23 tree and compile the
   affected files.
6. Update this table and `docs/SOURCES.md`.
