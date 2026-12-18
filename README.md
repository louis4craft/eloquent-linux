# Eloquent on Linux

Run the original [Google AI Edge Eloquent](https://developers.google.com/edge/eloquent) Windows desktop application on Linux using GE-Proton.

This community compatibility wrapper downloads the application directly from Google, extracts the installer, and applies the Direct3D shader compiler workaround. Eloquent itself is unchanged.

> **Experimental:** tested on Linux Mint 22.3 (Cinnamon/X11, x86_64), with Google Eloquent 1.7.0.12 and GE-Proton 11-11. The Microsoft shader compiler resolved rendering errors, Eloquent downloaded and used its local speech model, and the optional X11 bridge successfully inserted dictated text into a native Linux test field. Other desktop environments, Wayland, advanced voice editing and NPU acceleration have not been verified.

## Install

Requirements: an x86_64 Linux desktop, working Vulkan graphics drivers, Bash, Python 3, curl, 7-Zip, and standard Linux command-line utilities. On Debian/Ubuntu/Linux Mint, the installer dependencies can be installed with:

```bash
sudo apt install curl p7zip-full python3 util-linux
```

On recent distributions, the 7-Zip package may be called `7zip`. You also need the host graphics and audio libraries required by GE-Proton (Steam users usually already have them).

Download and run the installer as your regular user:

```bash
git clone https://github.com/louis4craft/eloquent-linux.git
cd eloquent-linux
bash install.sh --launch
```

For global push-to-talk dictation in native Linux applications, install the optional X11 bridge as well:

```bash
sudo apt install python3-xlib xdotool xclip gcc binutils libnotify-bin
bash install.sh --x11-hotkey --launch
```

Keep Eloquent's own Windows push-to-talk shortcut set to **Left Ctrl**. On X11, hold left Ctrl alone while focused on a text field in a Linux application, speak, and release it. Eloquent performs the speech recognition and optional text polishing. The bridge forwards the hotkey and pastes the resulting dictation into the original Linux window. If `notify-send` is available, Linux notifications indicate recording and processing.

Alternatively, download just the script first:

```bash
curl -fLO https://raw.githubusercontent.com/louis4craft/eloquent-linux/main/install.sh
bash install.sh --launch
```

The installer requires no `sudo`. It reuses GE-Proton 11-11 if it finds an existing Steam installation with that release. Otherwise it downloads the matching official GE-Proton archive into its own data directory and verifies its SHA-256 checksum. The first launch initializes a dedicated Windows environment. Eloquent downloads the speech and language models itself during setup, so allow additional disk space for them.

## Launch

Press the Super (Windows) key to open your desktop's application menu and search for **Eloquent** or **Google AI Edge Eloquent**. The installer extracts the original icon from Google's installer and creates the application-menu entry for you. On X11, when `wmctrl` is installed, selecting it again brings the existing Eloquent window forward.

Alternatively, run:

```bash
~/.local/bin/eloquent-linux
```

The installer also accepts `--launch` for immediate startup. Without that flag it installs the launcher and exits.

### X11 hotkey configuration

The optional bridge starts alongside Eloquent and stops when the app exits. It polls the X11 state of the configured key and checks whether another key is held to avoid triggering ordinary shortcuts. It reads only the new dictation from Eloquent's local history database for insertion into the original window. It does not record keyboard text or send anything over the network. The original Eloquent app remains responsible for model execution.

Left Ctrl is the default Linux hotkey. To avoid conflicts with Ctrl-based shortcuts, choose another single key, such as F9. The bridge still maps it to the original app's Left Ctrl shortcut:

```bash
ELOQUENT_HOTKEY=F9 ~/.local/bin/eloquent-linux
```

Disable the bridge for one launch with `ELOQUENT_X11_HOTKEY=0`, or disable its desktop notifications with `ELOQUENT_NOTIFY=0`. The bridge runs only on X11. Its status log is stored in `logs/x11-hotkey.log` under the application data directory. As a workaround for Wine's Windows keyboard hooks, the bridge uses Eloquent's local history format and may need adjustments if Google changes that format.

## Update

Run `bash install.sh` again to download Google's current Windows installer. The launcher switches to the newly extracted release while preserving the dedicated Proton prefix, preferences, and models. Previous application releases remain in the data directory so they are available for recovery if an update fails. Close Eloquent before updating.

The download uses Google's official HTTPS endpoint. Because Google may update the installer at the same URL, its SHA-256 is recorded in the release directory name. GE-Proton and the Microsoft shader compiler are pinned and checked against known SHA-256 values before use.

## Advanced usage and troubleshooting

- **No Steam installed:** the installer can download the pinned GE-Proton runtime, but direct Proton launches outside Steam depend on host libraries. GE-Proton officially supports non-Steam usage through [umu](https://github.com/Open-Wine-Components/umu-launcher). The direct launch used here has been tested with a native Steam installation. If the launcher fails on a different setup, please open an issue with your distribution and diagnostic log.
- **Proton path:** override automatic detection if you already have Proton installed elsewhere.

  ```bash
  ELOQUENT_PROTON=/absolute/path/to/GE-Proton/proton bash install.sh
  ```

- **Logs:** start Eloquent with diagnostics enabled and look for `steam-0.log` in the `logs` directory under the application data directory. Review the log for private information before attaching it to an issue.

  ```bash
  ELOQUENT_DEBUG=1 ~/.local/bin/eloquent-linux
  ```

- **Graphics:** the installer provides the native `d3dcompiler_47.dll` used by Winetricks, with `WINEDLLOVERRIDES=d3dcompiler_47=n,b`. This addresses rendering issues observed with the default Wine shader compiler. Vulkan driver or window-manager-specific issues may still occur.
- **Hardware:** Google also offers NPU-accelerated features on supported Windows hardware. NPU access through Proton has not been verified, and the initial test machine did not expose a compatible NPU. Model performance and system-wide hotkeys may vary.

By default, the installer uses these locations:

| Path | Contents |
| --- | --- |
| `~/.local/share/eloquent-linux/` | Application, original icon, Proton runtime if downloaded, Windows prefix, settings, and models |
| `~/.local/bin/eloquent-linux` | Launcher |
| `~/.local/share/applications/eloquent-linux.desktop` | Application-menu entry |

`XDG_DATA_HOME` and `ELOQUENT_BIN_DIR` can override the standard locations. `ELOQUENT_STEAM_DIR` can specify a nonstandard Steam directory.

To uninstall, close Eloquent and remove the three paths above. Removing the application data directory also deletes its settings, dictation history, and downloaded models. Copy anything you want to keep before doing so.

## Upstream projects

- [Google AI Edge Eloquent](https://developers.google.com/edge/eloquent) and its [official Windows installer](https://dl.google.com/eloquent-win/eloquent_win.exe)
- [GE-Proton](https://github.com/GloriousEggroll/proton-ge-custom), pinned to [11-11](https://github.com/GloriousEggroll/proton-ge-custom/releases/tag/GE-Proton11-11)
- [Winetricks](https://github.com/Winetricks/winetricks) and [Mozilla's shader compiler repository](https://github.com/mozilla/fxc2)

This is an unofficial community project, independent of Google, Microsoft, Valve, and GE-Proton. This repository distributes the installer and launcher scripts only. All application binaries, models, and third-party libraries are obtained separately and remain subject to their respective licenses and terms.

The scripts in this repository are released under the [MIT License](LICENSE).
