# Sources and licenses

## This project's scripts

`scripts/*.sh`, `scripts/*.py` and the workflow are build scripts written for
this project and provided as-is.

## Wine

- Source: WineHQ (`wine-mirror/wine`), compiled through Gcenx's MacPorts recipe
  or CodeWeavers' published source drop.
- License: LGPL-2.1-or-later (some components are MIT/BSD). Release artifacts
  contain Wine binaries, so redistribution must follow the LGPL: include the
  license text and a way to obtain the sources. Keep the version and source URL
  in the release notes; for strict compliance, attach `COPYING` to the release.
- This repository does not distribute Wine sources, only compiled artifacts.

## DXMT

- Source: <https://github.com/3Shain/dxmt>
- License: MIT through 0.80; LGPL-2.1-or-later from 0.81.
- Artifacts bundle `d3d10core.dll`, `d3d11.dll`, `dxgi.dll`, `nvngx.dll`,
  `winemetal.dll` and `x86_64-unix/winemetal.so`.
- DXMT 0.81 PE files carry no Authenticode signature.

## Patches

`patches/base/0014-*.diff` and `0015-*.diff` are derived from
[`riverfog7/macports-wine`](https://github.com/riverfog7/macports-wine)
(`emulators/wine-stable/files/`), originally from CodeWeavers' CrossOver patches
(hack 22435), and have been ported to WineHQ 11.23 (Cocoa type names, the
`macdrv_client_surface_create()` helper and the generated `configure` file).
`patches/base/0016-*.diff` and `0017-*.diff` are independent Vintner
implementations written for Wine. They are behavior-compatible with Whisky's
optional audio-follow and icon-template helpers, but the runtime does not link
or bundle those GPL-3.0 helper binaries. Wine patches are distributed under
Wine's LGPL terms.

`patches/base/0018-*.diff` is a backport of Wine merge request
[!12077](https://gitlab.winehq.org/wine/wine/-/merge_requests/12077)
(Masahito Suzuki), with the `winex11` part omitted. It is Wine code under
LGPL-2.1-or-later; the Vintner change is limited to the 11.23 patch context
and the omission of the X11 hunk.

The optional groups in `patches/` come from:

`anticheat/`:

- `1000`: CodeWeavers CrossOver 26.3.0 source drop (LGPL-2.1-or-later);
- `1001`-`1003`: Dawn Winery `wine-dwproton` `_dw` branch, commits
  `1f430f1c` (`wdfldr.sys` component loader), `03cacd05`
  (`WdfRegisterLibrary`), `52a939ef` (`wdf01000.sys` and service
  registration) and `612f4dbc` (`wpprecorder.sys`), rebased onto WineHQ
  11.23; Wine patches under LGPL-2.1-or-later;
- `1004`: Dawn Wine `dwproton-11.0-4`
  (<https://dawn.wine/dawn-winery/dwproton>), Wine patches under
  LGPL-2.1-or-later;
- `1006`: written for this project to enable the `wdfldr.sys`,
  `wdf01000.sys` and `wpprecorder.sys` modules in the generated `configure`
  script.

HoYoProtect (`1005`) is program-specific and now lives under `game/hoyo/`; it
is not part of the anti-cheat group.

`performance/`:

- `1007`: CodeWeavers CrossOver 26.3.0 msync (`dlls/ntdll/unix/msync.[ch]`,
  `server/msync.[ch]` and related changes; LGPL-2.1-or-later), forward-ported
  by the BDIH `wine-build` patch set. Vintner rebased the `start_main_thread()`
  hunk onto Wine 11.23 and regenerated the server protocol headers.

`game/` (program-specific; apply order in `game/manifest`):

- `1005`: [`Bob-Ddong-Iri-Hoyo/wine-build`](https://github.com/Bob-Ddong-Iri-Hoyo/wine-build)
  `hoyo/0015` (repository MIT; the patch modifies Wine code under
  LGPL-2.1-or-later) — HoYoProtect service/device stubs;
- `1100`: BDIH `wine-build` `hoyo/0007`, which already includes `hoyo/0008`
  (repository MIT; the patch modifies Wine code under LGPL-2.1-or-later).
  Vintner rebased the `CreateProcessInternalW` declaration hunk onto Wine
  11.23;
- `1101`: BDIH `wine-build` `hoyo/0010` (same terms), applied after `1100`;
- `1102`: BDIH `wine-build` `steam/0012` (same terms);
- `1200`: BDIH `wine-build` `hoyo/0001`, originally Dawn Winery commit
  `d213e972` (repository MIT; Wine patch under LGPL-2.1-or-later);
- `1201`: BDIH `wine-build` `hoyo/0009` (same terms), applied after `1200`;
- `1210`: Dawn Winery `_dw` commit `46f09637` (Wine patch under
  LGPL-2.1-or-later);
- `1220`: Dawn Winery `_dw` commit `4d4e006f` (same terms);
- `1230`: Dawn Winery `_dw` commit `eafb9319` (same terms).

The `game` group is a launcher compatibility helper, not a general Wine
improvement. It is disabled unless explicitly selected. The base build is the
recommended runtime; Proton-style vanilla Wine runs many games without these
groups. The optional groups are legacy experiments and are **not** part of the
Proton patch set; Proton is the preferred source for any new patch.

## ValveSoftware/wine (Proton)

- Source for general Wine patches: <https://github.com/ValveSoftware/wine>, the
  Wine fork used by <https://github.com/valvesoftware/proton>.
- Reference point: Proton 11.0-3, branch `proton_11.0`, commit
  `957ac7cfa4f533fe995b3cccdddf9646b25f16f0`.
- License: LGPL-2.1-or-later.
- Vintner does not redistribute the full fork. If a patch is adopted from it,
  the exact diff is vendored under `patches/` with the upstream commit
  in its header.

## Dawn Winery (game-specific reference)

- Organisation: <https://dawn.wine/dawn-winery>
- Wine fork: <https://dawn.wine/dawn-winery/wine-dwproton>, reference tag
  `dwproton-11.0-18` (commit `c3f38661`); `_dw` is the game-patch branch.
- The `1001`-`1003` patches in this repository are rebased from the `_dw`
  branch (`1f430f1c`, `03cacd05`, `52a939ef`, `612f4dbc`); `1004` remains a
  snapshot of the older `dwproton-11.0-4` (commit `466b7879`). Both are under
  Wine's LGPL-2.1-or-later terms.
- Dawn's per-game commits are a reference, not applied code, except for the
  vendored program patches `1210` (`46f09637`), `1220` (`4d4e006f`) and `1230`
  (`eafb9319`). The `1001`–`1004` patches and those three program patches are
  the only Dawn code redistributed here. All are under Wine's
  LGPL-2.1-or-later terms.
- The `dawn-signed` project signs Windows PE binaries with a custom root CA.
  Vintner does not use or redistribute those builds: the approach requires
  trusting a third-party CA and is not a clean Wine fix.

## Gcenx MacPorts recipe

Vendored at `vendor/macports-wine` from
<https://github.com/Gcenx/macports-wine>, commit
`7d18e12a7e9c6c05fbe3cef54357c3b2143dca2f`. The overlay's Portfiles and patch
files are committed so a build does not depend on a live clone. The recipe
states no license; it is included as a build input. The Wine patches it carries
remain under Wine's LGPL-2.1-or-later terms.

## CodeWeavers source drop

- Download: `https://media.codeweavers.com/pub/crossover/source/`
- `sources/wine` inside the drop is Wine source (LGPL); its build output may be
  redistributed.
- **The CrossOver.app binary is not part of the source drop and must not be
  redistributed.** The `crossover` flavor produces a Wine runtime only.
- Confirm CodeWeavers' source-drop terms before republishing a `crossover`
  artifact.

## GStreamer

`gstreamer=true` artifacts include `lib/GStreamer.framework`, its plugins and
`gst-plugin-scanner` (GStreamer 1.28.x, LGPL-2.1-or-later). The bundled framework
is relocatable: `winegstreamer.so` and `winedmo.so` point at it with a relative
`LC_RPATH`. The LGPL text is copied to
`wine/share/wine/licenses/GStreamer-LGPL-2.1.txt`; include the corresponding
source offer when redistributing. `gstreamer=false` artifacts do not contain it.

## Other runtime libraries

`wine/lib` contains gnutls, freetype, SDL2, libpcap, libinotify, the Vulkan
loader, MoltenVK and others from MacPorts, each under its own license
(LGPL/BSD/MIT/zlib and similar). Include the corresponding license texts when
redistributing.
