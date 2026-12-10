# Dawn Winery reference

Dawn Winery is a Linux/Proton community that maintains a large set of
anime-game fixes. It is useful as a **reference**, not as a base for a macOS
runtime.

- Organisation: <https://dawn.wine/dawn-winery>
- Proton build: <https://dawn.wine/dawn-winery/dwproton>
- Wine fork: <https://dawn.wine/dawn-winery/wine-dwproton>
- Signed PE builds: <https://dawn.wine/dawn-winery/dawn-signed>
- Reference tag: `dwproton-11.0-18`, commit
  `c3f38661d66e2a90d2c90cbea003fc6771a232d1`
- Patch branch at that time: `_dw`, head
  `71db69bd77edc29ca945c4374909868e04473d59`
- The `1001`-`1003` patches in this repository are rebased from `_dw` commits
  `1f430f1c`, `03cacd05`, `52a939ef` and `612f4dbc`; `1004` remains from the
  older `dwproton-11.0-4` tag (commit
  `466b7879f1d505f238114d6bc1c4d75e7319cb43`).

## What is worth reading

### Per-game commit history

The `_dw` branch carries small, named commits such as:

| Commit | Subject | App |
| --- | --- | --- |
| `46f09637` | `wintrust: Stub some APIs` | Honkai: Star Rail |
| `c59907b8` | `kernelbase: Delay return for VersionService.exe` | NIKKE |
| `4d4e006f` | `kernel32: Spoof GetProcAddress of KiUserApcDispatcher` | Duet Night Abyss |
| `55e8e141` | `server: Add a request to move a process to another session` | Hololive Dreams |
| `eafb9319` | `wine.inf.in: Add SystemStartOptions value` | Hololive Dreams |
| `3b9684ac` | `winecrt0: Use movdqu in the x86_64 setjmp/longjmp helpers` | Hololive Dreams |

Several of these touch shared, OS-independent Wine code (`wintrust`,
`kernelbase`, `kernel32`, `server`, `winecrt0`) and are candidates for
cherry-picking to WineHQ 11.23.

### Current wdfldr/KMDF stack

Dawn replaced its earlier `WdfVersionBind` approach with a larger driver
stack:

- `wdfldr.sys`: component loader and `WdfRegisterLibrary`
- `wdf01000.sys`: KMDF stub and function table
- `wpprecorder.sys`: stub library
- `services`/`csrss`: optional session-0 services

Our `1001`-`1003` use this newer stack. It replaces the earlier
`WdfVersionBind`/function-table patches, which Dawn reverted in `b73b44bf`,
`915f1ae7` and `862497d9`. The stack is rebased onto WineHQ 11.23; its
`wdfldr_main.c` and `wdf01000.sys` sources pass a syntax check against the
11.23 headers, but it still needs a full macOS CI build and runtime test.

### `dwproton` upstream status

The `dwproton` README states that, as of Wine 11.19, the vast majority of its
compatibility patches have either been upstreamed or already ship in other
Proton forks. This is a strong argument for the base-first policy: Wine 11.23
should need even fewer game-specific patches.

### Signed PE builds

`dawn-signed` publishes Wine, DXMT and DXVK builds whose **Windows PE**
binaries are signed with a Dawn Winery CA, and instructs users to import that
CA into the prefix's certificate store so `wintrust` checks pass. It lists
Gcenx macOS Wine builds, so it is the closest prior art for anti-cheat
acceptance on macOS.

Vintner does **not** adopt this by default:

- it requires trusting a third-party root CA inside every prefix;
- it is a code-signing workaround, not a clean Wine fix;
- it is security-sensitive and not reproducible from Vintner's inputs;
- macOS ad-hoc signing signs Mach-O files, not the Windows PE builtins that
  `wintrust` checks.

Treat it as evidence that anti-cheat may reject unsigned PE binaries, not as a
feature to ship silently.

## Not useful for macOS

Most of the `_dw` branch is Linux-specific: `winex11`/`winewayland` focus and
overlay handling, `SteamOS=1` launcher hacks, DXVK/DXVK-GPLAsync, FEX, and the
Proton/CachyOS build system. They do not map onto a `winemac` runtime.

## Adoption policy

1. Pick one upstream commit, not the whole branch.
2. Export only that commit and rebase it onto WineHQ 11.23.
3. Put it in the matching optional group, with the Dawn commit in the header.
4. Test it on macOS and record the result.
5. Keep the base runtime free of it unless the fix is clearly a general Wine
   bug.
