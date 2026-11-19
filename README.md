![oma-qdl window](screenshot.png)

# oma-qdl

A one-window Omarchy app for the Quick Downloader script. It adds HTTP(S), FTP,
magnet, `.torrent`, and yt-dlp downloads, shows progress, and manages the
incomplete queue. The C++ side owns state; the shell script does the actual
downloading. When **Follow Omarchy** is enabled, both follow the Omarchy accent,
window rounding, and language live.

Media downloads have full parity with the script's TUI menu: playlist choice,
video/audio format pickers, subtitles, embedded chapters, description file, and
save folder. The pickers show FPS, file size, audio channels, bitrate, language,
and which format yt-dlp treats as the default. Formats are fetched
asynchronously from `yt-dlp -J`, so the window stays responsive.

The four list screens now cover the TUI's management options too:

- **Active** — progress bars, percentage, downloaded/total bytes, status text,
  speed, ETA, task ID, and pause/resume/cancel for one or many selected downloads.
  While metadata is still pending the bar is indeterminate instead of looking stuck.
- **Waiting** — failed media jobs, paused downloads, errors, and canceled URLs in
  the same order as the TUI, with retry and clear actions.
- **History / Completed** — filterable logs with exact-line deletion, one at a time
  or in bulk. Completed rows show the downloaded file name with the finish time
  and can open, reveal, or copy the file; History rows can open or copy the URL.
  Both screens have a Clear all button.

Every list has an fzf-style filter (`/`), select-all/clear-selection, and a live
refresh every 2.5 seconds so terminal-initiated downloads show up here as well.
The GUI refreshes from one asynchronous `snapshot` call, so a slow daemon no
longer blocks the window. The URL field has a Paste button, and it clears itself
after a download is added.

The bottom bar holds the speed limit, presets, refresh, status, and theme
controls. Limits persist across daemon restarts, and the preset buttons set
`∞`, `1M`, `2M`, or `5M` without typing. The **Follow Omarchy** checkbox switches
between live Omarchy colors/rounding and the default theme, and remembers the
choice. Completion notifications use the file name and replace the previous
notification instead of stacking.

![Media options](screenshot-media.png)

The script lives at `data/integrated-downloader.sh` in this repo and is installed
to `/usr/share/oma-qdl/`. Point `OMA_QDL_SCRIPT` at another copy when developing.

## Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Add the URL in the field |
| `Ctrl+L` | Focus the URL field |
| `Ctrl+M` | Open media options |
| `Ctrl+Plus` / `Ctrl+Minus` | Increase / decrease UI text size |
| `/` | Filter the current list |
| `Ctrl+1` / `Ctrl+2` / `Ctrl+3` / `Ctrl+4` | Active / Waiting / History / Completed |
| `?` | Show shortcuts |
| `Q` | Quit |

## Commands

Every command is headless and prints JSON; errors go to stderr and exit 1.

```sh
oma-qdl open                       # GUI (default)
oma-qdl active                     # running downloads
oma-qdl queue                      # paused, failed, canceled, and failed media jobs
oma-qdl history | oma-qdl completed
oma-qdl snapshot                   # every list plus the speed limit in one call
oma-qdl history-clear LINE | oma-qdl completed-clear LINE
oma-qdl add URL
oma-qdl media URL [flags]          # --playlist --video ID --audio ID
                                   # --subs --chapters --description --dir PATH
oma-qdl formats URL [--playlist]   # IDs, labels, fps, size, channels, language, default
oma-qdl pause ID | oma-qdl resume ID | oma-qdl cancel ID
oma-qdl retry KIND VALUE | oma-qdl clear KIND VALUE
oma-qdl limit | oma-qdl setlimit SPEED
oma-qdl skill install              # install the bundled agent skill
```

`completed` entries include the recorded destination `path` when known, so the
GUI can open or reveal them. `setlimit` stores the normalized byte value in
`$XDG_DATA_HOME/qdl/speed_limit`; the next daemon start applies it automatically.

## Build, test, install

```sh
bin/build        # qmake6 + make -> build/oma-qdl
bin/test         # Qt Test suite and CLI checks, offscreen
bin/install      # makepkg -fsi -> launcher entry and icon
```

`bin/install` puts the binary in `/usr/bin`, the script in
`/usr/share/oma-qdl`, the icon in `hicolor`, and the `.desktop` file in
`/usr/share/applications`. Find it in the launcher with `Super + Space`.

Dependencies: `qt6-base`, `qt6-declarative`, `qt6-wayland`, `aria2`, `fzf`,
`curl`, `jq`, `yt-dlp`, `ffmpeg`, `libnotify`.

Theme and Translator follow Omacut and Monologue (MIT, David Heinemeier
Hansson); see LICENSE.
