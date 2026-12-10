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
