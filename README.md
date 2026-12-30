![Simple Download Manager window](screenshot.png)

# Simple Download Manager

A one-window desktop download manager built with Qt 6 and QML. It adds HTTP(S), FTP,
magnet, `.torrent`, and yt-dlp downloads, shows progress, and manages the
incomplete queue. The C++ side owns state; the shell script does the actual
downloading. When running on Omarchy, it follows the Omarchy accent and window
rounding automatically; otherwise it uses the built-in default theme.

Media downloads have full parity with the script's TUI menu: playlist choice,
video/audio format pickers, subtitles, embedded chapters, description file, and
save folder. The pickers show FPS, file size, audio channels, bitrate, language,
and which format yt-dlp treats as the default. Formats are fetched
asynchronously from `yt-dlp -J`, so the window stays responsive.

The four list screens cover the TUI's management options too:

- **Active** — progress bars, percentage, downloaded/total bytes, status text,
  speed, ETA, task ID, and pause/resume/cancel for one or many selected downloads.
  While metadata is still pending the bar is indeterminate instead of looking stuck.
- **Waiting** — failed media jobs, paused downloads, errors, and canceled URLs in
  the same order as the TUI, with retry and clear actions.
- **History / Completed** — filterable logs with exact-line deletion, one at a time
  or in bulk. Completed rows show the downloaded file name with the finish time
  and can open, reveal, or copy the file; History rows can open or copy the URL.
  Both screens have a Clear all button.

Every list has an fzf-style filter (`/`), select-all/clear-selection, download type
badges (`HTTP`, `Magnet`, `Torrent`, `yt-dlp`), and a live refresh every 2.5 seconds
so terminal-initiated downloads show up here as well.
The GUI refreshes from one asynchronous `snapshot` call, so a slow daemon no
longer blocks the window. The URL field has a Paste / Clear (`×`) button, a `+`
`.torrent` picker, and supports drag-and-drop for URLs, `.torrent` files, and `.txt`
lists. Closing the window while downloads are active offers **Finish in background**
or **Pause & quit**.

The bottom bar holds the status, UI **Text size**, and **Speed limit** controls
(limits persist across daemon restarts, with `∞`, `1M`, `2M`, `5M` presets). The
header **Deps** button opens the Dependencies dialog to verify, update `yt-dlp`, or
install missing tools, and **Settings** (`Ctrl+,`) houses **General** settings
(default download folder, concurrent downloads, `yt-dlp` browser cookies, proxy URL,
and app updates), **Help**, and troubleshooting **Logs** (`~/.local/share/qdl/app.log`).
Completion notifications use the file name and replace the previous notification
instead of stacking.

![Media options](screenshot-media.png)

The script lives at `data/integrated-downloader.sh` in this repo and is installed
to `/usr/share/simple-download-manager/` (or `/usr/local/share/simple-download-manager/`). Point `SDM_SCRIPT`
at another copy when developing.

## Easy Install (All Distributions)

`./bin/install` automatically detects your distribution, installs missing Qt 6
and downloader dependencies (always fetching or updating the latest official
`yt-dlp` release from GitHub), builds `simple-download-manager`, creates the
native package (`.pkg.tar.zst`, `.deb`, or `.rpm`), and installs the binary,
script, desktop entry, and icon.

### 1. Arch Linux / Omarchy / Manjaro / EndeavourOS
```bash
sudo pacman -S --needed git base-devel
git clone https://github.com/gskumar-lab/simple-download-manager.git
cd simple-download-manager
./bin/install
```
<details>
<summary>Manual dependency install & makepkg build</summary>

```bash
sudo pacman -S --needed base-devel qt6-base qt6-declarative qt6-wayland aria2 fzf curl jq yt-dlp ffmpeg libnotify
cd pkgbuild && makepkg -fsi
```
</details>

### 2. Debian / Ubuntu / Linux Mint / Pop!_OS
Install `git` (if missing), clone the repo, and run `./bin/install`:
```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/gskumar-lab/simple-download-manager.git
cd simple-download-manager
./bin/install
```
`./bin/install` automatically installs missing Qt 6 development/QML packages
(`g++`, `make`, `qmake6`, `qt6-base-dev`, `qt6-declarative-dev`,
`qml6-module-qtquick`, `qml6-module-qtquick-window`, `qml6-module-qtquick-controls`,
`qml6-module-qtquick-dialogs`, `qml6-module-qtquick-layouts`, `qml6-module-qtquick-templates`,
`qml6-module-qtqml-models`, `qml6-module-qtqml-workerscript`, `libxkbcommon-dev`),
runtime tools (`aria2`, `fzf`, `curl`, `jq`, `ffmpeg`, `libnotify-bin`, `nodejs`),
and the latest official `yt-dlp` release binary to `/usr/local/bin/yt-dlp`
before building and installing the `.deb` package.

> **Note on `yt-dlp`:** Debian/Ubuntu/Linux Mint APT repositories ship outdated
> `yt-dlp` versions that fail on YouTube with `HTTP Error 400: Precondition check failed`
> (returning only storyboard images). Always use the latest official `yt-dlp`
> binary (`sudo yt-dlp -U` to update) alongside `nodejs` (or `deno`).

<details>
<summary>Manual dependency install & .deb build</summary>

```bash
sudo apt-get update
sudo apt-get install -y \
  git g++ make qmake6 qt6-base-dev qt6-declarative-dev \
  qml6-module-qtquick qml6-module-qtquick-window \
  qml6-module-qtquick-controls qml6-module-qtquick-dialogs qml6-module-qtquick-layouts \
  qml6-module-qtquick-templates qml6-module-qtqml-models \
  qml6-module-qtqml-workerscript libxkbcommon-dev \
  aria2 fzf curl jq ffmpeg libnotify-bin nodejs

# Install current yt-dlp binary (x86_64; use yt-dlp_linux_aarch64 on ARM64)
sudo curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux -o /usr/local/bin/yt-dlp
sudo chmod a+rx /usr/local/bin/yt-dlp

./debian/build-deb.sh
sudo apt install -y ./build/simple-download-manager_*.deb
# Or using debhelper: dpkg-buildpackage -us -uc -b
```
</details>

### 3. Fedora / RHEL / CentOS / Rocky Linux / AlmaLinux
```bash
sudo dnf install -y git
git clone https://github.com/gskumar-lab/simple-download-manager.git
cd simple-download-manager
./bin/install
```
`./bin/install` installs missing build and runtime dependencies (`gcc-c++`,
`make`, `rpm-build`, `qt6-qtbase-devel`, `qt6-qtdeclarative-devel`, `aria2`,
`fzf`, `curl`, `jq`, `libnotify`, `yt-dlp`, and `ffmpeg` or `ffmpeg-free`)
before building and installing the `.rpm` package.

<details>
<summary>Manual dependency install & .rpm build</summary>

```bash
sudo dnf install -y gcc-c++ make rpm-build qt6-qtbase-devel qt6-qtdeclarative-devel aria2 fzf curl jq libnotify yt-dlp
./rpm/build-rpm.sh
sudo dnf install -y build/rpmbuild/RPMS/*/*.rpm
```
</details>

### 4. openSUSE / SUSE
```bash
sudo zypper install -y git
git clone https://github.com/gskumar-lab/simple-download-manager.git
cd simple-download-manager
./bin/install
```
<details>
<summary>Manual dependency install & .rpm build</summary>

```bash
sudo zypper install -y gcc-c++ make rpm-build qt6-base-devel qt6-declarative-devel aria2 fzf curl jq yt-dlp libnotify-tools
./rpm/build-rpm.sh
sudo zypper install -y --allow-unsigned-rpm build/rpmbuild/RPMS/*/*.rpm
```
</details>

## Launching
Launch **Simple Download Manager** from your application launcher, or run:
```sh
simple-download-manager
```

## Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Add the URL in the field |
| `Ctrl+L` | Focus the URL field |
| `Ctrl+M` | Open media options |
| `Ctrl+,` | Open settings |
| `Ctrl+Plus` / `Ctrl+Minus` / `Ctrl+0` | Increase / decrease / reset UI text size |
| `/` | Filter the current list |
| `Ctrl+1` / `Ctrl+2` / `Ctrl+3` / `Ctrl+4` | Active / Waiting / History / Completed |
| `?` | Show shortcuts |
| `Q` | Quit (prompts to finish in background or pause if active) |

## Browser Extension

Keep Simple Download Manager open and install the bundled extension from **Settings → Help → Browser extension** (or directly from `extension/`):

1. **Chrome / Chromium / Brave / Edge**: Open `chrome://extensions`, enable **Developer mode**, click **Load unpacked**, and select the `extension/` folder.
2. **Firefox**: Open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on…**, and select `extension/manifest.json`.
3. Use the **URL** tab to paste a link (or click **Use tab**) and download a file (`aria2`) or media (**Best Quality** / **Select Options…**), use the **Page Files** tab to multi-select downloadable links on the current page, or right-click any link/page/media via the **Simple Download Manager** context menu.

You can also launch links via the `simple-download-manager://add?url=...` or `simple-download-manager://media?url=...` URI scheme.

## Commands

Every command is headless and prints JSON; errors go to stderr and exit 1.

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

`completed` entries include the recorded destination `path` when known, so the
GUI can open or reveal them. `setlimit` stores the normalized byte value in
`$XDG_DATA_HOME/qdl/speed_limit`; the next daemon start applies it automatically.

## Development: Build & Test

```sh
./bin/build                  # qmake6 + make -> build/simple-download-manager
./bin/test                   # Qt Test suite and CLI checks, offscreen
./bin/install                # Auto-detect distro, install deps, build & install package
./appimage/build-appimage.sh # Stage AppDir / build portable AppImage (with linuxdeploy)
```

## License

Theme and Translator follow Omacut and Monologue (MIT, David Heinemeier
Hansson); see [LICENSE](LICENSE).
