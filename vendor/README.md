# Vendored build inputs

These files are pinned copies of upstream build recipes. They are committed so
a build does not depend on a live clone of a small upstream repository.

## macports-wine

- Upstream: <https://github.com/Gcenx/macports-wine>
- Commit: `7d18e12a7e9c6c05fbe3cef54357c3b2143dca2f`
- Contents: the overlay's Portfiles, patch files and helper files, copied
  without `.git`.

`prepare-overlay.sh` copies this tree and adds the Vintner base patches and the
selected optional groups. The workflow's `overlay_ref` input bypasses the
vendored copy and clones the upstream repository at that revision; it is meant
for testing a newer recipe, not for normal builds.

To update the snapshot:

```sh
git clone https://github.com/Gcenx/macports-wine.git /tmp/gcenx
git -C /tmp/gcenx checkout <commit>
rsync -a --delete --exclude .git --exclude .DS_Store \
  /tmp/gcenx/ vendor/macports-wine/
git -C /tmp/gcenx rev-parse HEAD > vendor/macports-wine/COMMIT
```

Update `NOTICE.md` if the upstream licensing changes.

## Compatibility patch reference

`vendor/proton/README.md` records the Proton Wine fork revision used as the
trusted source for general Wine patches. `vendor/dawn/README.md` records the
Dawn Winery patch reference and the candidate game-specific commits. The forks
themselves are not vendored; any adopted patch is exported and committed under
`scripts/patches/`.

## Not vendored

- WineHQ source: fetched by the MacPorts recipe from `wine-mirror/wine`, pinned
  by the recipe's version. It is a large upstream release, not a small project.
- ValveSoftware/wine (the Proton Wine fork): a full Wine tree used as a patch
  reference. Individual adopted patches are vendored under `scripts/patches/`.
- Dawn Winery `wine-dwproton`: a full Wine tree used as a per-game reference.
  Only the `1001`-`1004` snapshot from `dwproton-11.0-4` is applied; any further
  adopted commit is vendored under `scripts/patches/`.
- DXMT 0.81: a release tarball pinned by SHA-256 in the build input. It is a
  binary renderer, not source that Vintner patches.
- CrossOver sources: a CodeWeavers tarball pinned by SHA-256 for the `crossover`
  flavor.
- MacPorts dependencies: fetched by MacPorts from their upstream projects.

If you want the DXMT tarball or a Wine source tarball committed as well, add it
under `vendor/` and point the corresponding script at the local file.
