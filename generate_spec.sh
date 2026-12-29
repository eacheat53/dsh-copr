#!/usr/bin/env bash
set -euo pipefail

FEED_URL="${DSH_FEED_URL:-https://download.deepseek.com/dsh-desk/feeds/linux-x64/stable-linux.yml}"
FEED_FILE=""
SPEC_FILE="deepseek-harness.spec"
RELEASE_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --feed-file)
      FEED_FILE="$2"
      shift 2
      ;;
    --release)
      RELEASE_OVERRIDE="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -n "$FEED_FILE" ]]; then
  FEED_CONTENT="$(cat "$FEED_FILE")"
else
  FEED_CONTENT="$(curl -fsSL "$FEED_URL")"
fi

eval "$(
  FEED_CONTENT="$FEED_CONTENT" python3 - <<'PY'
import os, re, shlex, sys

text = os.environ["FEED_CONTENT"]
lines = text.splitlines()

def parse_top_scalars(lines):
    out = {}
    i = 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r'^([A-Za-z0-9_]+):\s*(.*)$', line)
        if not m:
            i += 1
            continue
        key, val = m.group(1), m.group(2).strip()
        if val in ('>-', '>', '|-', '|'):
            chunks = []
            i += 1
            while i < len(lines) and (lines[i].startswith(' ') or lines[i].startswith('\t')):
                chunks.append(lines[i].strip())
                i += 1
            out[key] = ' '.join(chunks) if val.startswith('>') else '\n'.join(chunks)
            continue
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        out[key] = val
        i += 1
    return out

data = parse_top_scalars(lines)
ver = data.get("version", "").strip()
url = data.get("path", "").strip()
sha512 = data.get("sha512", "").strip()
rel_date = data.get("releaseDate", "").strip()

if not ver or not url or not sha512:
    sys.stderr.write(f"Incomplete feed metadata: {data!r}\n")
    sys.exit(1)

if not url.startswith("https://"):
    sys.stderr.write(f"Unexpected non-HTTPS AppImage URL: {url}\n")
    sys.exit(1)

# RPM sorts '~' lower than final release: 0.4.0~rc.1 < 0.4.0
if "-" in ver:
    base, pre = ver.split("-", 1)
    rpm_ver = f"{base}~{pre.replace('-', '.')}"
else:
    rpm_ver = ver

for k, v in [
    ("UPSTREAM_VERSION", ver),
    ("RPM_VERSION", rpm_ver),
    ("ASSET_URL", url),
    ("ASSET_SHA512", sha512),
    ("RELEASE_DATE", rel_date),
]:
    print(f"{k}={shlex.quote(v)}")
PY
)"

PREV_UPSTREAM=""
PREV_URL=""
PREV_SHA512=""
PREV_RELEASE=""
PREV_CHANGELOG=""
if [[ -f "$SPEC_FILE" ]]; then
  PREV_UPSTREAM="$(awk '/^%global upstream_version / {print $3; exit}' "$SPEC_FILE" || true)"
  PREV_URL="$(awk '/^Source0:/ {print $2; exit}' "$SPEC_FILE" | cut -d'#' -f1 || true)"
  PREV_SHA512="$(awk '/^%global source_sha512 / {print $3; exit}' "$SPEC_FILE" || true)"
  PREV_RELEASE="$(awk '/^%global package_release / {print $3; exit}' "$SPEC_FILE" || true)"
  PREV_CHANGELOG="$(awk 'found {print} /^%changelog$/ {found=1}' "$SPEC_FILE" || true)"
fi

if [[ -n "$RELEASE_OVERRIDE" ]]; then
  PKG_RELEASE="$RELEASE_OVERRIDE"
elif [[ "$PREV_UPSTREAM" == "$UPSTREAM_VERSION" && "$PREV_URL" == "$ASSET_URL" && "$PREV_SHA512" == "$ASSET_SHA512" && -n "$PREV_RELEASE" ]]; then
  PKG_RELEASE="$PREV_RELEASE"
else
  PKG_RELEASE="1"
fi

if [[ "$PREV_UPSTREAM" == "$UPSTREAM_VERSION" && "$PREV_URL" == "$ASSET_URL" && "$PREV_SHA512" == "$ASSET_SHA512" && "$PREV_RELEASE" == "$PKG_RELEASE" && -n "$PREV_CHANGELOG" ]]; then
  CHANGELOG_BLOCK="$PREV_CHANGELOG"
else
  TODAY="$(LC_ALL=C date "+%a %b %d %Y")"
  NEW_ENTRY="* ${TODAY} Automation <actions@github.com> - ${RPM_VERSION}-${PKG_RELEASE}
- ${CHANGELOG_MSG:-Repackage official DeepSeek Harness Linux x86_64 AppImage ${UPSTREAM_VERSION}}"
  if [[ -n "$PREV_CHANGELOG" ]]; then
    CHANGELOG_BLOCK="${NEW_ENTRY}

${PREV_CHANGELOG}"
  else
    CHANGELOG_BLOCK="${NEW_ENTRY}"
  fi
fi

cat <<EOF > "$SPEC_FILE"
%global debug_package %{nil}
%global _debugsource_packages 0
%global __os_install_post %{nil}
%global __arch_install_post %{nil}
%global _build_id_links none

%global upstream_version ${UPSTREAM_VERSION}
%global package_version ${RPM_VERSION}
%global package_release ${PKG_RELEASE}
%global source_sha512 ${ASSET_SHA512}
%global base_dir %{_libdir}/deepseek-harness-base

Name:           deepseek-harness
Version:        %{package_version}
Release:        %{package_release}%{?dist}
Summary:        Official DeepSeek Harness desktop application (purge-friendly CoW launcher)

License:        MIT
URL:            https://github.com/deepseek-ai/deepseek-harness
Source0:        ${ASSET_URL}#/%{name}-%{version}-x86_64.AppImage
EOF

cat <<'SPEC_BODY' >> "$SPEC_FILE"

ExclusiveArch:  x86_64
AutoReqProv:    no
BuildRequires:  python3-pillow

Requires:       alsa-lib
Requires:       at-spi2-core
Requires:       bash
Requires:       cairo
Requires:       coreutils
Requires:       cups-libs
Requires:       dbus-libs
Requires:       expat
Requires:       glib2
Requires:       glibc
Requires:       grep
Requires:       gtk3
Requires:       hicolor-icon-theme
Requires:       libX11
Requires:       libXScrnSaver
Requires:       libXcomposite
Requires:       libXcursor
Requires:       libXdamage
Requires:       libXext
Requires:       libXfixes
Requires:       libXi
Requires:       libXrandr
Requires:       libXtst
Requires:       libdrm
Requires:       libgcc
Requires:       libnotify
Requires:       libsecret
Requires:       libxcb
Requires:       libxkbcommon
Requires:       mesa-libgbm
Requires:       nspr
Requires:       nss
Requires:       pango
Requires:       systemd-libs
Requires:       util-linux
Requires:       xdg-utils

%description
DeepSeek Harness official Linux desktop application repackaged into an RPM.
The immutable upstream payload is installed under %{base_dir}; the launcher
materializes a per-user writable copy in ~/.local/share/DeepSeek Harness using
copy-on-write reflinks (zero extra disk space on Btrfs/XFS) so plugins that
unpack or patch resources/app.asar work without root while keeping RPM
verification and dnf upgrades clean.

%prep
rm -rf squashfs-root deepseek-harness.AppImage
expected_hex="$(printf '%s' '%{source_sha512}' | base64 -d | od -An -v -tx1 | tr -d ' \n')"
actual_hex="$(sha512sum '%{SOURCE0}' | awk '{print $1}')"
if [ "$actual_hex" != "$expected_hex" ]; then
  echo "SHA-512 mismatch for %{SOURCE0}" >&2
  echo "  expected: $expected_hex" >&2
  echo "  actual:   $actual_hex" >&2
  exit 1
fi
cp -p '%{SOURCE0}' ./deepseek-harness.AppImage
chmod +x ./deepseek-harness.AppImage
./deepseek-harness.AppImage --appimage-extract >/dev/null
test -x squashfs-root/deepseek-harness
test -f squashfs-root/resources/app.asar
test -f squashfs-root/usr/share/icons/hicolor/1024x1024/apps/deepseek-harness.png

%build
# Upstream ships prebuilt Electron, Node.js, and Python runtimes inside the AppImage.

%install
install -dm0755 %{buildroot}%{base_dir}
cp -a squashfs-root/. %{buildroot}%{base_dir}/
rm -f %{buildroot}%{base_dir}/.DirIcon \
      %{buildroot}%{base_dir}/deepseek-harness.png \
      %{buildroot}%{base_dir}/deepseek-harness.desktop
printf '%s\n' '%{version}-%{release}' > %{buildroot}%{base_dir}/.rpm-stamp
chmod -R u=rwX,go=rX %{buildroot}%{base_dir}
chmod 0755 %{buildroot}%{base_dir}/deepseek-harness \
           %{buildroot}%{base_dir}/chrome-sandbox \
           %{buildroot}%{base_dir}/chrome_crashpad_handler \
           %{buildroot}%{base_dir}/AppRun

install -dm0755 %{buildroot}%{_bindir}
cat <<'LAUNCHER' > %{buildroot}%{_bindir}/deepseek-harness
#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${DSH_RPM_BASE_DIR:-/usr/lib64/deepseek-harness-base}"
USER_DIR="${DSH_USER_APP_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/DeepSeek Harness}"
LOCK_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK_FILE="${LOCK_DIR}/deepseek-harness-sync-${UID}.lock"

SYNC_ONLY=0
FORCE_RESYNC=0
APP_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --sync-only)
      SYNC_ONLY=1
      ;;
    --resync)
      FORCE_RESYNC=1
      ;;
    *)
      APP_ARGS+=("$arg")
      ;;
  esac
done

sync_user_copy() {
  local base_stamp="" user_stamp=""
  if [[ -r "$BASE_DIR/.rpm-stamp" ]]; then
    base_stamp="$(cat "$BASE_DIR/.rpm-stamp")"
  fi
  if [[ -r "$USER_DIR/.rpm-stamp" ]]; then
    user_stamp="$(cat "$USER_DIR/.rpm-stamp")"
  fi

  if [[ "$FORCE_RESYNC" -eq 0 && -n "$base_stamp" && "$base_stamp" == "$user_stamp" && -x "$USER_DIR/deepseek-harness" ]]; then
    return 0
  fi

  mkdir -p "$(dirname "$USER_DIR")"
  local stage="${USER_DIR}.sync.$$"
  local old="${USER_DIR}.old.$$"
  rm -rf "$stage" "$old"
  mkdir -p "$stage"
  cp -a --no-preserve=ownership --reflink=auto "$BASE_DIR/." "$stage/"
  chmod -R u+w "$stage/resources"

  if [[ -e "$USER_DIR" ]]; then
    mv "$USER_DIR" "$old"
  fi
  if ! mv "$stage" "$USER_DIR"; then
    if [[ -e "$old" && ! -e "$USER_DIR" ]]; then
      mv "$old" "$USER_DIR" || true
    fi
    rm -rf "$stage"
    exit 1
  fi
  rm -rf "$old"
}

complete_linux_purge_swap() {
  local res="$USER_DIR/resources"
  local prompt_lib="$res/app/dsh/node_modules/@deepseek-ai/dsh-system-prompt/lib/index.js"
  if [[ -f "$res/app.asar" \
     && -f "$res/app/package.json" \
     && -e "$res/app/runtime" \
     && -f "${prompt_lib}.dshpurge.bak" ]] \
     && grep -q '\[dsh-purge\]' "$prompt_lib" 2>/dev/null; then
    mv -f "$res/app.asar" "$res/app.asar.bak"
  fi
}

mkdir -p "$LOCK_DIR"
(
  flock -x 9
  sync_user_copy
  complete_linux_purge_swap
) 9>"$LOCK_FILE"

if [[ "$SYNC_ONLY" -eq 1 ]]; then
  exit 0
fi

# Never export APPIMAGE so Electron's AppImage self-updater stays disabled; dnf owns upgrades.
unset APPIMAGE APPDIR

if [[ -d "$USER_DIR/usr/lib" ]]; then
  export LD_LIBRARY_PATH="${USER_DIR}/usr/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
fi

HAVE_NO_SANDBOX=0
for arg in "${APP_ARGS[@]}"; do
  if [[ "$arg" == "--no-sandbox" ]]; then
    HAVE_NO_SANDBOX=1
    break
  fi
done

NO_SANDBOX=()
if [[ "$HAVE_NO_SANDBOX" -eq 0 ]] && ! unshare -Ur true 2>/dev/null; then
  NO_SANDBOX=(--no-sandbox)
fi

exec "$USER_DIR/deepseek-harness" "${NO_SANDBOX[@]}" "${APP_ARGS[@]}"
LAUNCHER
chmod 0755 %{buildroot}%{_bindir}/deepseek-harness

install -Dpm0644 squashfs-root/usr/share/icons/hicolor/1024x1024/apps/deepseek-harness.png \
  %{buildroot}%{_datadir}/pixmaps/deepseek-harness.png

python3 - <<'ICONPY'
import os
from PIL import Image

src = "squashfs-root/usr/share/icons/hicolor/1024x1024/apps/deepseek-harness.png"
root = "%{buildroot}%{_datadir}/icons/hicolor"
img = Image.open(src).convert("RGBA")
for size in (48, 64, 128, 256, 512):
    out_dir = os.path.join(root, f"{size}x{size}", "apps")
    os.makedirs(out_dir, exist_ok=True)
    img.resize((size, size), Image.Resampling.LANCZOS).save(
        os.path.join(out_dir, "deepseek-harness.png"), format="PNG", optimize=True
    )
ICONPY

install -dm0755 %{buildroot}%{_datadir}/applications
cat <<'DESKTOP' > %{buildroot}%{_datadir}/applications/deepseek-harness.desktop
[Desktop Entry]
Name=DeepSeek Harness
Comment=Electron desktop shell for a bundled dsh runtime and external plugins
Exec=/usr/bin/deepseek-harness %U
TryExec=/usr/bin/deepseek-harness
Terminal=false
Type=Application
Icon=deepseek-harness
StartupWMClass=deepseek-harness
Categories=Development;
MimeType=x-scheme-handler/dsh;
DESKTOP

%files
%{base_dir}
%{_bindir}/deepseek-harness
%{_datadir}/applications/deepseek-harness.desktop
%{_datadir}/pixmaps/deepseek-harness.png
%{_datadir}/icons/hicolor/*/apps/deepseek-harness.png
SPEC_BODY

cat <<EOF >> "$SPEC_FILE"

%changelog
${CHANGELOG_BLOCK}
EOF

echo "Generated ${SPEC_FILE} for official Linux AppImage ${UPSTREAM_VERSION} (RPM version: ${RPM_VERSION}-${PKG_RELEASE})"
