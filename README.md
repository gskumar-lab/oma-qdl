# Simple Download Manager

**A clean, fast desktop download manager for Linux and Windows — HTTP(S), torrents, and media in one window.**

Simple Download Manager brings together `aria2` (HTTP(S), FTP, magnet links, and `.torrent` files) and `yt-dlp` (videos, audio, and playlists) inside a single responsive Qt 6 desktop window—without browser bloat or terminal guesswork.

Paste or drop any link, pick exact video/audio streams when you want them, throttle bandwidth in one click, and manage active, waiting, history, and completed downloads in one place.

![Simple Download Manager window](screenshot.png)

## Why Simple Download Manager?

- **Cross-platform desktop UI (Linux & Windows)** — Native desktop dialogs, Explorer/file-manager file reveal (`Show`), system tray integration with completion notifications, and single-instance `simple-download-manager://` URI handling.
- **One window for every download** — Handle direct files, magnets, `.torrent` files, multi-line URL pastes, `.txt` URL lists, and `yt-dlp` media with clear type badges (`HTTP`, `Magnet`, `Torrent`, `yt-dlp`).
- **Full media control without the CLI** — Fetch `yt-dlp` formats asynchronously with built-in timeouts and retries, then pick playlists, video/audio streams (FPS, size, channels, bitrate, language), subtitles, chapters, descriptions, and save folders.
- **Browser extension & drag-and-drop** — Drop links or files anywhere on the window, or use the bundled extension to send single links, multi-select downloadable files on a page, or right-click via the context menu.
- **Stay in control of your queue** — Pause, resume, cancel, retry, or bulk-clear across **Active**, **Waiting**, **History**, and **Completed** tabs with live fuzzy filtering (`/`) and an **Offline** indicator when connectivity drops.
- **Zero-friction setup & troubleshooting** — Built-in **Deps** checker (verifies tools, flags outdated `yt-dlp`, installs missing dependencies with 1 click), live proxy/concurrency validation, GitHub update check + in-app updater, and live **Logs** in Settings.
- **Fits your desktop** — Follows Omarchy's accent colors and window rounding automatically on Omarchy Linux, and uses a crisp Material Dark theme everywhere else.

## Download & Install

### Windows (Installer or Portable ZIP)

Download `simple-download-manager-<version>-win64-setup.exe` or `simple-download-manager-<version>-win64.zip` from [GitHub Releases](https://github.com/gskumar-lab/oma-qdl/releases) (or GitHub Actions artifacts):

- Runs a **native C++ engine** directly against `aria2c.exe`, `yt-dlp.exe`, and `ffmpeg.exe` (no Bash, WSL, `jq`, or `curl` required).
- Clicking **Deps → Install missing** (or `simple-download-manager deps install`) downloads the official Windows binaries into `%LOCALAPPDATA%\SimpleDownloadManager\bin` with **no admin/UAC prompt required**.
- To build/package locally on Windows (Qt 6 MSVC + `windeployqt` + optional Inno Setup):
  ```powershell
  .\windows\package.ps1
  ```

### Linux (1-Line Install: Arch, Debian/Ubuntu/Mint, Fedora, openSUSE)

`./bin/install` detects your distribution, installs Qt 6 and downloader dependencies (always fetching or updating the latest official `yt-dlp` release from GitHub), builds `simple-download-manager`, and installs the native package (`.pkg.tar.zst`, `.deb`, or `.rpm`):

```bash
git clone https://github.com/gskumar-lab/oma-qdl.git && cd oma-qdl && ./bin/install
```

<details>
<summary>Manual dependency install & package builds (by Linux distro)</summary>

#### Arch Linux / Omarchy / Manjaro / EndeavourOS
```bash
sudo pacman -S --needed base-devel qt6-base qt6-declarative aria2 curl jq ffmpeg
cd pkgbuild && makepkg -fsi
```

#### Debian / Ubuntu / Linux Mint / Pop!_OS
> **Note on `yt-dlp`:** Debian/Ubuntu APT repositories ship outdated `yt-dlp` versions that fail on YouTube (`HTTP Error 400`). `./bin/install` installs the latest official `yt-dlp` binary to `/usr/local/bin/yt-dlp` alongside `nodejs`.

```bash
sudo apt-get update
sudo apt-get install -y \
  git g++ make qmake6 qt6-base-dev qt6-declarative-dev \
  qml6-module-qtquick qml6-module-qtquick-window \
  qml6-module-qtquick-controls qml6-module-qtquick-dialogs qml6-module-qtquick-layouts \
  qml6-module-qtquick-templates qml6-module-qtqml-models \
  qml6-module-qtqml-workerscript \
  aria2 curl jq ffmpeg libnotify-bin nodejs

# Install current yt-dlp binary (x86_64; use yt-dlp_linux_aarch64 on ARM64)
sudo curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux -o /usr/local/bin/yt-dlp
sudo chmod a+rx /usr/local/bin/yt-dlp

./debian/build-deb.sh
sudo apt install -y ./build/simple-download-manager_*.deb
```

#### Fedora / RHEL / CentOS / Rocky Linux / AlmaLinux
```bash
sudo dnf install -y gcc-c++ make rpm-build qt6-qtbase-devel qt6-qtdeclarative-devel aria2 curl jq libnotify nodejs
./rpm/build-rpm.sh
sudo dnf install -y build/rpmbuild/RPMS/*/*.rpm
```

#### openSUSE / SUSE
```bash
sudo zypper install -y gcc-c++ make rpm-build qt6-base-devel qt6-declarative-devel aria2 curl jq libnotify-tools nodejs
./rpm/build-rpm.sh
sudo zypper install -y --allow-unsigned-rpm build/rpmbuild/RPMS/*/*.rpm
```

#### Portable AppImage
```bash
./appimage/build-appimage.sh
```
</details>

## How to use it

1. **Launch Simple Download Manager** from your Start Menu / app launcher (or run `simple-download-manager`).
2. **Add a download** — Paste one or more URLs, click `+` to browse for a `.torrent` file, or drag-and-drop links, `.torrent` files, or `.txt` URL lists onto the window and press **Add** (`Space`).
3. **Download media with options** — Click **Media** (`Ctrl+M`) to fetch formats asynchronously, choose video/audio streams, toggle subtitles, chapters, or description, and set a destination folder.
4. **Manage your lists** — Switch between **Active**, **Waiting**, **History**, and **Completed** (`Ctrl+1`–`4`), filter any list with `/`, and pause, resume, retry, open, reveal (`Show`), or copy items individually or in bulk.
5. **Control your bandwidth** — Type a speed limit (like `2M` or `500K`) or click a preset (**Unlimited**, `1M`, `2M`, `5M`) in the footer. Settings apply immediately and persist across restarts.
6. **Close safely** — If downloads are active when closing or pressing `Q`, choose **Finish in background** (minimizes to tray and notifies on completion) or **Pause & quit**.

![Media options](screenshot-media.png)

## Browser Extension

Send links directly from your browser using the bundled extension (open **Settings → Help → Browser extension** for the folder path):

1. **Chrome / Chromium / Brave / Edge**: Open `chrome://extensions`, enable **Developer mode**, click **Load unpacked**, and select the `extension/` folder.
2. **Firefox**: Open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on…**, and select `extension/manifest.json`.
3. Keep Simple Download Manager open and use:
   - **`URL` tab**: Paste a link (or click **Use tab**) and send it as **File (`aria2`)**, **Best Quality (`yt-dlp`)**, or **Select Options…** (opens the Media dialog in the app).
   - **`Page Files` tab**: Scans the active page for downloadable files (`.zip`, `.iso`, `.deb`, `.exe`, `.mp4`, `.torrent`, `magnet:`, etc.) for batch selection.
   - **Right-click menu**: Right-click any link, page, video, or audio element under **Simple Download Manager**.

Links can also be triggered from any app or script via `simple-download-manager://add?url=...`, `simple-download-manager://media?url=...`, or `simple-download-manager://media-options?url=...`.

## Settings, Dependencies & Troubleshooting

- **Deps** (header button): Shows status for required (`aria2c`, `yt-dlp`, `ffmpeg`, plus `jq` and `curl` on Linux) and optional (`js-runtime`, plus `notify-send` on Linux) tools, flags outdated `yt-dlp`, and offers one-click **Verify**, **Update yt-dlp**, and **Install missing**.
- **Settings (`Ctrl+,`)**:
  - **General**: Default download folder, max concurrent downloads (`aria2c`), `yt-dlp` browser cookies (`Firefox`, `Chrome`, `Chromium`, `Brave`, `Edge`), validated HTTP/SOCKS5 proxy URL (applied live to `aria2c`, `yt-dlp`, and GitHub update checks), and in-app updater.
  - **Help**: Keyboard shortcuts, drag-and-drop tips, engine/script info, and **Browser extension** setup.
  - **Logs**: Live troubleshooting log viewer (`~/.local/share/qdl/app.log` on Linux, `%LOCALAPPDATA%\simple-download-manager\qdl\app.log` on Windows) with **Copy logs**, **Open folder**, and **Clear logs**.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `Space` | Add the URL in the field |
| `Ctrl+L` | Focus the URL field |
| `Ctrl+M` | Open media options |
| `Ctrl+,` | Open settings |
| `Ctrl+Plus` / `Ctrl+Minus` / `Ctrl+0` | Increase / decrease / reset UI text size |
| `/` | Filter the current list |
| `Ctrl+1` / `Ctrl+2` / `Ctrl+3` / `Ctrl+4` | Active / Waiting / History / Completed |
| `?` | Open Help in Settings |
| `Q` | Quit (prompts to finish in background or pause if active) |

## Terminal (CLI) usage

Every command is headless and prints JSON on `stdout` (errors go to `stderr` and exit `1`):

```sh
simple-download-manager open                       # GUI (default)
simple-download-manager active                     # running downloads
simple-download-manager queue                      # paused, failed, canceled, and failed media jobs
simple-download-manager history | simple-download-manager completed
simple-download-manager snapshot                   # every list plus the speed limit in one call
simple-download-manager history-clear LINE | simple-download-manager completed-clear LINE
simple-download-manager add URL
simple-download-manager media URL [flags]          # --playlist --video ID --audio ID
                                                   # --subs --chapters --description --dir PATH
simple-download-manager formats URL [--playlist]   # IDs, labels, fps, size, channels, language, default
simple-download-manager pause ID | simple-download-manager resume ID | simple-download-manager cancel ID
simple-download-manager retry KIND VALUE | simple-download-manager clear KIND VALUE
simple-download-manager limit | simple-download-manager setlimit SPEED
simple-download-manager deps [verify | install]     # check or install runtime dependencies
simple-download-manager logs [--clear]             # view or clear troubleshooting logs
simple-download-manager skill install              # install the bundled agent skill
```

## Good to know

- **Dual engine backend**: On Windows (or Linux with `SDM_NATIVE_ENGINE=1`), `DownloaderEngine` talks directly to `aria2c` JSON-RPC and `yt-dlp` in C++. On Linux, [integrated-downloader.sh](data/integrated-downloader.sh) is also installed to `/usr/share/simple-download-manager/` (override via `SDM_SCRIPT` for development).
- **Build & test**:
  ```sh
  ./bin/build                  # qmake6 + make -> build/simple-download-manager
  ./bin/test                   # Qt Test suite and CLI checks, offscreen
  ./bin/install                # Auto-detect Linux distro, install deps, build & install
  .\windows\package.ps1        # Windows release build + windeployqt ZIP + Inno Setup
  ```

## License

MIT — see [LICENSE](LICENSE).
