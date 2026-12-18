# Eloquent on Linux

Run the original [Google AI Edge Eloquent](https://developers.google.com/edge/eloquent) Windows desktop application on Linux using GE-Proton.

This community compatibility wrapper downloads the application directly from Google, extracts the installer, and applies the Direct3D shader compiler workaround. Eloquent itself is unchanged.

> **Experimental:** the initial setup was tested on Linux Mint 22.3 (Cinnamon/X11, x86_64), with Google Eloquent 1.7.0.12 and GE-Proton 11-11. The application window launched and the Microsoft shader compiler removed the rendering errors observed with Wine's compiler. Local speech recognition, text polishing, and system-wide dictation shortcuts still need end-to-end testing. Other Linux distributions and hardware have not been verified.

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

Alternatively, download just the script first:

```bash
curl -fLO https://raw.githubusercontent.com/louis4craft/eloquent-linux/main/install.sh
bash install.sh --launch
```

The installer requires no `sudo`. It reuses GE-Proton 11-11 if it finds an existing Steam installation with that release. Otherwise it downloads the matching official GE-Proton archive into its own data directory and verifies its SHA-256 checksum. The first launch initializes a dedicated Windows environment. Eloquent downloads the speech and language models itself during setup, so allow additional disk space for them.

## Launch

Choose **Eloquent (Linux)** from your application menu or run:

```bash
~/.local/bin/eloquent-linux
```

The installer also accepts `--launch` for immediate startup. Without that flag it installs the launcher and exits.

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
| `~/.local/share/eloquent-linux/` | Application, Proton runtime if downloaded, Windows prefix, settings, and models |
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
