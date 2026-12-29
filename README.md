# DeepSeek Harness COPR Repository

Automated RPM packaging for the official Linux `x86_64` AppImage of [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), synced daily from the official release feed via GitHub Actions and built on Fedora COPR.

[![Copr build status](https://copr.fedorainfracloud.org/coprs/frugally7417/dsh/package/deepseek-harness/status_image/last_build.png)](https://copr.fedorainfracloud.org/coprs/frugally7417/dsh/)

## Design: RPM-managed & Purge-friendly

- **Immutable RPM payload**: Installed to `/usr/lib64/deepseek-harness-base` (keeps `rpm -V` clean, avoids colliding with `dsh-purge`'s default `/opt/DeepSeek Harness` discovery list, and stays multi-user / multiseat safe).
- **Per-user CoW copy**: `/usr/bin/deepseek-harness` syncs `/usr/lib64/deepseek-harness-base` into `~/.local/share/DeepSeek Harness` using `cp -a --no-preserve=ownership --reflink=auto` whenever the RPM version changes (zero extra disk space on Btrfs/XFS).
- **Zero-root `dsh-purge` support**: Because `~/.local/share/DeepSeek Harness` is owned by the current user and already in `dsh-purge`'s default discovery paths, unpacking `resources/app.asar` and applying/reverting patches works without root.
- **No AppImage self-updater conflict**: `APPIMAGE` is unset on launch so `dnf upgrade` cleanly manages updates. On upgrade, the launcher refreshes `~/.local/share/DeepSeek Harness` cleanly; re-apply `dsh-purge` afterwards as usual.

## Enable COPR & Install

```sh
sudo dnf copr enable frugally7417/dsh
sudo dnf install deepseek-harness
```

Useful launcher flags:

- `deepseek-harness --sync-only` — sync `~/.local/share/DeepSeek Harness` without opening the window.
- `deepseek-harness --resync` — reset `~/.local/share/DeepSeek Harness` back to the clean RPM base before launching.

## Architecture Support

- `x86_64` (matches official upstream Linux Desktop AppImage)

## GitHub Actions Setup

1. Create the COPR project `frugally7417/dsh` with the desired Fedora `x86_64` chroots (e.g. `fedora-43-x86_64`, `fedora-44-x86_64`, `fedora-45-x86_64`, `fedora-rawhide-x86_64`).
2. Add repository secret `COPR_CONFIG` with the contents of `~/.config/copr`.
3. Push to `main` or manually trigger **Update Spec & Build COPR**.
