# Simple Download Manager

**Your clean, fast Linux download manager — HTTP, torrents, and media in one window.**

Simple Download Manager brings together `aria2` (for HTTP(S), FTP, magnets, and `.torrent` files) and `yt-dlp` (for videos, audio, and playlists) inside a single, responsive Qt 6 desktop window—without browser bloat or terminal guesswork.

Paste or drop any link, pick exact video/audio formats when you want them, throttle your speed in one click, and manage every active, waiting, or completed download in one place.

![Simple Download Manager window](screenshot.png)

## Why Simple Download Manager?

- **One window for every download** — Handle direct files, magnets, `.torrent` files, `.txt` URL lists, and `yt-dlp` media with clear type badges (`HTTP`, `Magnet`, `Torrent`, `yt-dlp`).
- **Full media control without the CLI** — Fetch `yt-dlp` formats asynchronously and pick playlists, video/audio streams (with FPS, size, channels, bitrate, and language), subtitles, chapters, descriptions, and save folders.
- **Browser extension & drag-and-drop** — Drop links or files anywhere on the window, or use the bundled browser extension to send single links, multi-select downloadable files on a page, or right-click via the context menu.
- **Stay in control of your queue** — Pause, resume, cancel, retry, or bulk-clear across **Active**, **Waiting**, **History**, and **Completed** tabs, with live `fzf`-style filtering (`/`).
- **Zero-friction setup & troubleshooting** — Built-in **Deps** checker (verifies tools, detects outdated `yt-dlp`, and installs missing packages), in-app update check, and a **Logs** tab in Settings.
- **Fits your desktop** — Follows Omarchy's accent and window rounding automatically when running on Omarchy, and uses a clean default theme everywhere else.

## Download & Install

### 1-Line Install (Arch, Debian/Ubuntu/Mint, Fedora, openSUSE)

`./bin/install` detects your distribution, installs missing Qt 6 and downloader dependencies (always fetching or updating the latest official `yt-dlp` release from GitHub), builds `simple-download-manager`, and installs the native package (`.pkg.tar.zst`, `.deb`, or `.rpm`):

```bash
git clone https://github.com/gskumar-lab/oma-qdl.git && cd oma-qdl && ./bin/install
```

<details>
<summary>Manual dependency install & package builds (by distribution)</summary>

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
  aria2 fzf curl jq ffmpeg libnotify-bin nodejs

# Install current yt-dlp binary (x86_64; use yt-dlp_linux_aarch64 on ARM64)
sudo curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux -o /usr/local/bin/yt-dlp
sudo chmod a+rx /usr/local/bin/yt-dlp

./debian/build-deb.sh
sudo apt install -y ./build/simple-download-manager_*.deb
```

#### Fedora / RHEL / CentOS / Rocky Linux / AlmaLinux
```bash
sudo dnf install -y gcc-c++ make rpm-build qt6-qtbase-devel qt6-qtdeclarative-devel aria2 fzf curl jq libnotify nodejs
./rpm/build-rpm.sh
sudo dnf install -y build/rpmbuild/RPMS/*/*.rpm
```

#### openSUSE / SUSE
```bash
sudo zypper install -y gcc-c++ make rpm-build qt6-base-devel qt6-declarative-devel aria2 fzf curl jq libnotify-tools nodejs
./rpm/build-rpm.sh
sudo zypper install -y --allow-unsigned-rpm build/rpmbuild/RPMS/*/*.rpm
```

#### Portable AppImage
```bash
./appimage/build-appimage.sh
```
</details>

## How to use it

1. **Launch Simple Download Manager** from your app launcher (or run `simple-download-manager`).
2. **Add a download** — Paste a URL, click `+` to browse for a `.torrent` file, or drag-and-drop any link, `.torrent`, or `.txt` URL list onto the window and press **Add** (`Space`).
3. **Download media with options** — Click **Media** (`Ctrl+M`) to fetch available formats asynchronously, pick video/audio streams, toggle subtitles, chapters, or description, and choose a save folder.
4. **Manage your lists** — Switch between **Active**, **Waiting**, **History**, and **Completed** (`Ctrl+1`–`4`), filter any list with `/`, and pause, resume, retry, open, reveal, or copy items individually or in bulk.
5. **Control your bandwidth** — Type a speed limit (like `2M` or `500K`) or click a preset (`∞`, `1M`, `2M`, `5M`) in the bottom bar. Limits are saved across daemon restarts.
6. **Close safely** — If downloads are still running when you close the window or press `Q`, choose **Finish in background** (hides the window and exits when done) or **Pause & quit**.

![Media options](screenshot-media.png)

## Browser Extension

Send links directly from your browser using the bundled extension (open **Settings → Help → Browser extension** for the folder path):

1. **Chrome / Chromium / Brave / Edge**: Open `chrome://extensions`, enable **Developer mode**, click **Load unpacked**, and select the `extension/` folder.
2. **Firefox**: Open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on…**, and select `extension/manifest.json`.
3. Keep Simple Download Manager open and use:
   - **`URL` tab**: Paste a link (or click **Use tab**) and send it as a **File (`aria2`)**, **Best Quality (`yt-dlp`)**, or **Select Options…** (opens the Media dialog in the app).
   - **`Page Files` tab**: Automatically scans the active page for downloadable files (`.zip`, `.iso`, `.deb`, `.mp4`, `.torrent`, `magnet:`, etc.) so you can filter and download multiple files at once.
   - **Right-click menu**: Right-click any link, page, video, or audio element under **Simple Download Manager**.

You can also open links from scripts or external apps via `simple-download-manager://add?url=...`, `simple-download-manager://media?url=...`, or `simple-download-manager://media-options?url=...`.

## Settings, Dependencies & Troubleshooting

- **Deps** (header button): Shows live status for required (`aria2c`, `yt-dlp`, `ffmpeg`, `jq`, `curl`) and optional (`fzf`, `notify-send`, `node`/`deno`) tools, highlights missing or outdated `yt-dlp`, and offers one-click **Verify**, **Update yt-dlp**, and **Install Missing**.
- **Settings (`Ctrl+,`)**:
  - **General**: Default download folder, max concurrent downloads (`aria2c`), `yt-dlp` browser cookies (`Firefox`, `Chrome`, `Chromium`, `Brave`, `Edge`), HTTP/SOCKS5 proxy URL, and in-app GitHub update check.
  - **Help**: Keyboard shortcuts, drag-and-drop tips, backend script path, and **Browser extension** setup.
  - **Logs**: Live troubleshooting log viewer (`~/.local/share/qdl/app.log`) with **Copy logs**, **Open folder**, and **Clear logs**.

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
simple-download-manager skill install              # install the bundled agent skill
```

## Good to know

- **Backend script**: The downloader script lives at [integrated-downloader.sh](data/integrated-downloader.sh) and is installed to `/usr/share/simple-download-manager/` (or `/usr/local/share/simple-download-manager/`). Set `SDM_SCRIPT` to test a different copy during development.
- **Speed limits**: `setlimit` stores the normalized byte value in `$XDG_DATA_HOME/qdl/speed_limit` and applies it automatically on the next `aria2` daemon start.
- **Build & test**:
  ```sh
  ./bin/build                  # qmake6 + make -> build/simple-download-manager
  ./bin/test                   # Qt Test suite and CLI checks, offscreen
  ./bin/install                # Auto-detect distro, install deps, build & install package
  ./appimage/build-appimage.sh # Stage AppDir / build portable AppImage (with linuxdeploy)
  ```

## License

Theme and Translator follow Omacut and Monologue (MIT, David Heinemeier Hansson); see [LICENSE](LICENSE).
