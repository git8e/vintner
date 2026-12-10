# Proton patch reference

The trusted source for general Wine patches is the Wine fork used by Proton:

- Proton: <https://github.com/valvesoftware/proton>
- Wine fork: <https://github.com/ValveSoftware/wine>
- Reference release: Proton 11.0-3
- Reference branch: `proton_11.0`
- Reference commit: `957ac7cfa4f533fe995b3cccdddf9646b25f16f0`

The full fork is not copied here. It is a complete Wine tree and targets Linux;
copying it would duplicate the WineHQ source and most of its patches would not
apply to the macOS 11.23 tree.

## Adopting a patch

1. Identify the upstream commit in `ValveSoftware/wine` and export only that
   change (`git show <commit>` or `git format-patch -1 <commit>`).
2. Rebase it onto the WineHQ 11.23 source used by the `devel` flavour.
3. Put the result in `scripts/patches/<group>/` and keep the upstream commit
   and Proton release in the patch header.
4. Add the file to `docs/PATCHES.md` and `NOTICE.md`.
5. Verify it on macOS and record the result in the group's documentation.

Proton proves that a base Wine build can run many games without per-game
configuration. Prefer the base runtime; add a patch only for a concrete,
reproducible failure.
