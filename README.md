![oma-qdl window](screenshot.png)

# oma-qdl

A one-window Omarchy app for the Quick Downloader script. It adds HTTP(S), FTP,
magnet, `.torrent`, and yt-dlp downloads, shows progress, and manages the
incomplete queue. The C++ side owns state; the shell script does the actual
downloading. Both follow the Omarchy accent, window rounding, and language live.

Media downloads have full parity with the script's TUI menu: playlist choice,
video/audio format pickers, subtitles, embedded chapters, description file, and
save folder. Formats are fetched asynchronously from `yt-dlp -J`, so the window
stays responsive.

![Media options](screenshot-media.png)

The script lives at `data/integrated-downloader.sh` in this repo and is installed
to `/usr/share/oma-qdl/`. Point `OMA_QDL_SCRIPT` at another copy when developing.

## Shortcuts

| Key | Action |
| --- | --- |
| `Space` | Add the URL in the field |
| `Ctrl+L` | Focus the URL field |
| `Ctrl+M` | Open media options |
| `Ctrl+R` | Refresh |
| `Ctrl+1` / `Ctrl+2` / `Ctrl+3` | Active / Incomplete / History |
| `?` | Show shortcuts |
| `Q` | Quit |

## Commands

Every command is headless and prints JSON; errors go to stderr and exit 1.

```sh
oma-qdl open                       # GUI (default)
oma-qdl active                     # running downloads
oma-qdl queue                      # paused, failed, canceled, and failed media jobs
oma-qdl history | oma-qdl completed
oma-qdl add URL
oma-qdl media URL [flags]          # --playlist --video ID --audio ID
                                   # --subs --chapters --description --dir PATH
oma-qdl formats URL [--playlist]   # video/audio format IDs and labels
oma-qdl pause ID | oma-qdl resume ID | oma-qdl cancel ID
oma-qdl retry KIND VALUE | oma-qdl clear KIND VALUE
oma-qdl limit | oma-qdl setlimit SPEED
oma-qdl skill install              # install the bundled agent skill
```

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
