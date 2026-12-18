#!/usr/bin/env bash
set -euo pipefail

# Tested with Eloquent 1.7.0.12 and GE-Proton 11-11 on Linux Mint 22.3 (x86_64, X11).
readonly google_url='https://dl.google.com/eloquent-win/eloquent_win.exe'
readonly ge_version='GE-Proton11-11'
readonly ge_archive="${ge_version}-x86_64.tar.gz"
readonly ge_url="https://github.com/GloriousEggroll/proton-ge-custom/releases/download/${ge_version}/${ge_archive}"
readonly ge_sha256='aa85986cada5709aa8bbfa8add7f3bfb925cbe15710c98995898d308ff2ca3c1'
readonly compiler_url='https://raw.githubusercontent.com/mozilla/fxc2/9aba9b11079303d5577e0e3eb455f4d00f3b5946/dll/d3dcompiler_47.dll'
readonly compiler_sha256='4432bbd1a390874f3f0a503d45cc48d346abc3a8c0213c289f4b615bf0ee84f3'

usage() {
    cat <<'HELP'
Usage: bash install.sh [--launch] [--x11-hotkey]

Installs the original Google AI Edge Eloquent Windows application for the
current Linux user. No root privileges or Windows installation are needed.

Options:
  --launch              Launch Eloquent immediately after installation.
  --x11-hotkey          Install the optional X11 global dictation bridge.
  --help                Show this help.

Environment overrides:
  ELOQUENT_PROTON       Absolute path to a compatible Proton executable.
  ELOQUENT_BIN_DIR      Directory for the launcher (default: ~/.local/bin).
  ELOQUENT_STEAM_DIR    Steam installation directory, if needed.
  XDG_DATA_HOME         Data and application-menu directory (standard XDG).
HELP
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
launch=false
hotkey=false
for option in "$@"; do
    case "$option" in
        --help|-h) usage; exit 0 ;;
        --launch) launch=true ;;
        --x11-hotkey) hotkey=true ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || fail 'Linux x86_64 is required.'
[[ "$EUID" -ne 0 ]] || fail 'Run this installer as your regular user, without sudo.'

for tool in curl sha256sum tar python3 flock realpath; do
    command -v "$tool" >/dev/null || fail "Missing dependency: $tool"
done
if [[ "$hotkey" == true ]]; then
    script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    [[ -f "$script_dir/hotkey/eloquent-x11.py" && -f "$script_dir/hotkey/wine-key-relay.c" ]] || fail 'Clone the full repository to install the X11 hotkey bridge.'
    for tool in gcc objcopy ld xdotool xclip; do
        command -v "$tool" >/dev/null || fail "Missing X11 hotkey dependency: $tool"
    done
    python3 -c 'import Xlib' 2>/dev/null || fail 'Install the Python Xlib package (python3-xlib) to use the X11 hotkey bridge.'
fi
if command -v 7zz >/dev/null; then
    extractor=7zz
elif command -v 7z >/dev/null; then
    extractor=7z
else
    fail 'Install 7-Zip (7zip or p7zip-full) and try again.'
fi

umask 022
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
data_dir="$data_home/eloquent-linux"
bin_dir="${ELOQUENT_BIN_DIR:-$HOME/.local/bin}"
mkdir -p "$data_dir/releases" "$data_dir/runtime" "$data_dir/compatdata" "$data_home/applications" "$bin_dir"
data_dir="$(realpath "$data_dir")"
launcher="$data_dir/launch.sh"
command_path="$bin_dir/eloquent-linux"
if [[ -e "$command_path" || -L "$command_path" ]]; then
    [[ -L "$command_path" && "$(readlink "$command_path")" == "$launcher" ]] || fail "Launcher path already in use: $command_path"
fi

# Prevent concurrent installers from changing the current release or runtime.
exec 9>"$data_dir/install.lock"
flock -n 9 || fail 'Another Eloquent installation is already running.'
stage="$(mktemp -d "$data_dir/.install.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

download() {
    curl --fail --location --show-error --retry 2 --proto '=https' --proto-redir '=https' --output "$2" "$1"
}
verify_sha256() {
    printf '%s  %s\n' "$2" "$1" | sha256sum --check --status || fail "Checksum mismatch: $(basename "$1")"
}

# Prefer the exact Proton version used for the initial compatibility test.
steam_dirs=(
    "$HOME/.local/share/Steam"
    "$HOME/.steam/root"
    "$HOME/.steam/steam"
    "$HOME/.var/app/com.valvesoftware.Steam/data/Steam"
    "$data_home/Steam"
)
steam_dir="${ELOQUENT_STEAM_DIR:-}"
if [[ -z "$steam_dir" ]]; then
    for candidate in "${steam_dirs[@]}"; do
        if [[ -d "$candidate" ]]; then steam_dir="$candidate"; break; fi
    done
fi
if [[ -z "$steam_dir" ]]; then
    # Direct Proton launch needs this variable even for a non-Steam app.
    steam_dir="$data_dir/steam"
    mkdir -p "$steam_dir"
fi
[[ -d "$steam_dir" ]] || fail "Steam directory not found: $steam_dir"
steam_dir="$(realpath "$steam_dir")"

proton="${ELOQUENT_PROTON:-}"
if [[ -n "$proton" ]]; then
    [[ -x "$proton" && -f "$proton" ]] || fail "Invalid Proton executable: $proton"
else
    for candidate in "$steam_dir" "${steam_dirs[@]}"; do
        for folder in "${ge_version}-x86_64" "$ge_version"; do
            if [[ -x "$candidate/compatibilitytools.d/$folder/proton" ]]; then
                proton="$candidate/compatibilitytools.d/$folder/proton"
                break 2
            fi
        done
    done
fi
if [[ -z "$proton" ]]; then
    runtime_dir="$data_dir/runtime/${ge_version}-x86_64"
    proton="$runtime_dir/proton"
    if [[ ! -x "$proton" ]]; then
        printf 'Downloading %s from its official GitHub release…\n' "$ge_version"
        download "$ge_url" "$stage/$ge_archive"
        verify_sha256 "$stage/$ge_archive" "$ge_sha256"
        mkdir "$stage/proton"
        tar --extract --gzip --file "$stage/$ge_archive" --directory "$stage/proton"
        extracted_runtime="$stage/proton/${ge_version}-x86_64"
        [[ -x "$extracted_runtime/proton" ]] || fail 'Unexpected Proton release archive layout.'
        [[ ! -e "$runtime_dir" ]] || fail "Incomplete existing runtime at $runtime_dir; move it aside and rerun."
        mv -- "$extracted_runtime" "$runtime_dir"
    fi
fi
proton="$(realpath "$proton")"
printf 'Using Proton: %s\n' "$proton"

if [[ "$hotkey" == true ]]; then
    printf 'Building the X11 keyboard relay…\n'
    proton_root="$(dirname "$proton")"
    wine_dlls="$proton_root/files/lib/wine/x86_64-windows"
    [[ -f "$wine_dlls/kernel32.dll" && -f "$wine_dlls/user32.dll" ]] || fail 'This Proton build does not provide the Windows DLLs required to build the relay.'
    mkdir "$stage/hotkey"
    gcc -c -Wall -Wextra -Wno-main -mabi=ms -mno-red-zone -ffreestanding -fno-stack-protector \
        -fno-asynchronous-unwind-tables -fno-ident -fno-pic -fno-pie -O2 \
        -o "$stage/relay.elf.o" "$script_dir/hotkey/wine-key-relay.c"
    objcopy -O pe-x86-64 "$stage/relay.elf.o" "$stage/relay.o"
    ld -mi386pep --subsystem console --entry main -o "$stage/hotkey/wine-key-relay.exe" \
        "$stage/relay.o" "$wine_dlls/kernel32.dll" "$wine_dlls/user32.dll"
    install -m 0755 "$script_dir/hotkey/eloquent-x11.py" "$stage/hotkey/eloquent-x11.py"
fi

printf 'Downloading Google AI Edge Eloquent from Google…\n'
download "$google_url" "$stage/eloquent_win.exe"
read -r installer_sha _ < <(sha256sum "$stage/eloquent_win.exe")
"$extractor" x -y "-o$stage/extracted" "$stage/eloquent_win.exe" >/dev/null
shopt -s nullglob
apps=("$stage"/extracted/app-*/eloquent_prod.exe)
[[ ${#apps[@]} -eq 1 ]] || fail 'Unexpected Eloquent installer layout. Please report this issue.'
app_dir="$(dirname "${apps[0]}")"
[[ -f "$app_dir/flutter_windows.dll" && -d "$app_dir/data" ]] || fail 'The installer is missing required Eloquent files.'
version="$(basename "$app_dir")"
[[ "$version" =~ ^app-[0-9]+(\.[0-9]+)*$ ]] || fail 'Unexpected application version directory.'

printf 'Installing the Direct3D shader compiler workaround…\n'
download "$compiler_url" "$stage/d3dcompiler_47.dll"
verify_sha256 "$stage/d3dcompiler_47.dll" "$compiler_sha256"
install -m 0644 "$stage/d3dcompiler_47.dll" "$app_dir/d3dcompiler_47.dll"
release_dir="$data_dir/releases/${version}-${installer_sha:0:12}"
if [[ ! -d "$release_dir" ]]; then
    mv -- "$app_dir" "$release_dir"
else
    # Keep an already running copy intact when installing the same release again.
    [[ -f "$release_dir/eloquent_prod.exe" && -f "$release_dir/flutter_windows.dll" && -d "$release_dir/data" ]] || fail "Incomplete release at $release_dir; move it aside and rerun."
    if ! cmp -s "$stage/d3dcompiler_47.dll" "$release_dir/d3dcompiler_47.dll"; then
        mv -f -- "$app_dir/d3dcompiler_47.dll" "$release_dir/d3dcompiler_47.dll"
    fi
fi

printf '%s\n' "$proton" > "$stage/proton-path"
printf '%s\n' "$steam_dir" > "$stage/steam-path"
cat > "$stage/launch.sh" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail

base="$(dirname "$(readlink -f -- "${BASH_SOURCE[0]}")")"
read -r proton < "$base/proton-path"
read -r steam_dir < "$base/steam-path"
app_dir="$(readlink -f -- "$base/current")"
if [[ ! -x "$proton" || ! -f "$app_dir/eloquent_prod.exe" ]]; then
    printf 'Eloquent or Proton is missing. Rerun the installer.\n' >&2
    exit 1
fi

# Selecting the menu entry again should bring the existing Eloquent window forward.
if [[ "${XDG_SESSION_TYPE:-x11}" == x11 && -d "$base/compatdata/pfx" ]] && command -v wmctrl >/dev/null; then
    current_prefix="$(realpath "$base/compatdata/pfx")"
    while read -r window_id desktop pid host title; do
        if [[ "$pid" =~ ^[0-9]+$ && "$title" == Eloquent && -r "/proc/$pid/comm" ]] && [[ "$(cat "/proc/$pid/comm" 2>/dev/null)" == eloquent_prod.e ]]; then
            process_prefix="$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^WINEPREFIX=//p')" || continue
            if [[ -n "$process_prefix" && "$(realpath "$process_prefix" 2>/dev/null)" == "$current_prefix" ]]; then
                wmctrl -ia "$window_id" && exit 0
            fi
        fi
    done < <(wmctrl -lp)
fi

export STEAM_COMPAT_DATA_PATH="$base/compatdata"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="$steam_dir"
export SteamAppId=0 SteamGameId=0
export WINEDLLOVERRIDES='d3dcompiler_47=n,b'
if [[ "${ELOQUENT_DEBUG:-0}" == 1 ]]; then
    mkdir -p "$base/logs"
    export PROTON_LOG=1 PROTON_LOG_DIR="$base/logs"
fi
cd "$app_dir"
if [[ -f "$base/hotkey/eloquent-x11.py" && "${ELOQUENT_X11_HOTKEY:-1}" != 0 && "${XDG_SESSION_TYPE:-x11}" == x11 && -n "${DISPLAY:-}" ]]; then
    mkdir -p "$base/logs"
    "$proton" run "$app_dir/eloquent_prod.exe" "$@" &
    app_pid=$!
    python3 "$base/hotkey/eloquent-x11.py" --compatdata "$base/compatdata" \
        --proton "$proton" --relay "$base/hotkey/wine-key-relay.exe" \
        --launcher-pid "$app_pid" --key "${ELOQUENT_HOTKEY:-Control_L}" \
        >> "$base/logs/x11-hotkey.log" 2>&1 &
    bridge_pid=$!
    trap 'kill "$bridge_pid" 2>/dev/null || true' EXIT
    wait "$app_pid"
else
    exec "$proton" run "$app_dir/eloquent_prod.exe" "$@"
fi
LAUNCHER
install -m 0755 "$stage/launch.sh" "$stage/launcher-ready"
# Publish the new application only after extraction and checks have succeeded.
mv -f -- "$stage/proton-path" "$data_dir/proton-path"
mv -f -- "$stage/steam-path" "$data_dir/steam-path"
mv -f -- "$stage/launcher-ready" "$launcher"
if [[ "$hotkey" == true ]]; then
    mkdir -p "$data_dir/hotkey"
    mv -f -- "$stage/hotkey/eloquent-x11.py" "$data_dir/hotkey/eloquent-x11.py"
    mv -f -- "$stage/hotkey/wine-key-relay.exe" "$data_dir/hotkey/wine-key-relay.exe"
fi
ln -s -- "$release_dir" "$stage/current"
mv -Tf -- "$stage/current" "$data_dir/current"
ln -sfn -- "$launcher" "$command_path"

# Quote the Exec argument as required by the freedesktop desktop entry format.
# Escape characters in the command that have special meaning to desktop launchers.
desktop_exec="${launcher//\\/\\\\}"
desktop_exec="${desktop_exec//\"/\\\"}"
desktop_exec="${desktop_exec//\$/\\\$}"
desktop_exec="${desktop_exec//\`/\\\`}"
desktop_exec="${desktop_exec//%/%%}"

# Use the original icon from Google's installer without redistributing the asset.
original_icon="$release_dir/data/eloquent_prod.assets/logo-icon-only.png"
desktop_icon='audio-input-microphone'
if [[ -f "$original_icon" ]]; then
    install -m 0644 "$original_icon" "$stage/eloquent.png"
    mv -f -- "$stage/eloquent.png" "$data_dir/eloquent.png"
    desktop_icon="${data_dir//\\/\\\\}/eloquent.png"
else
    printf 'Original Eloquent icon was not found; using the microphone icon.\n' >&2
fi

cat > "$stage/eloquent-linux.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Google AI Edge Eloquent
Comment=Local AI speech recognition and dictation
Comment[de]=Lokale KI-Spracherkennung und Diktat
Exec="$desktop_exec"
Icon=$desktop_icon
Terminal=false
Categories=Utility;
Keywords=Eloquent;Dictation;Speech;Voice;AI;
Keywords[de]=Eloquent;Diktat;Sprache;Spracherkennung;KI;
StartupNotify=true
DESKTOP
mv -f -- "$stage/eloquent-linux.desktop" "$data_home/applications/eloquent-linux.desktop"
if command -v update-desktop-database >/dev/null; then
    update-desktop-database "$data_home/applications" || true
fi

printf '\nInstalled Eloquent %s.\n' "${version#app-}"
printf 'Launch from the applications menu or run: %s\n' "$command_path"
printf 'Application data and models: %s\n' "$data_dir/compatdata"
if [[ "$hotkey" == true ]]; then
    printf 'X11 hotkey bridge installed. Hold left Ctrl alone to dictate into other Linux apps.\n'
fi
if [[ "$launch" == true ]]; then
    rm -rf -- "$stage"
    trap - EXIT
    exec 9>&-
    exec "$launcher"
fi
