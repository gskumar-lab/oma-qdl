---
name: oma-qdl
description: Queue and manage downloads on this machine through oma-qdl. Use when asked to download a URL/torrent or media, check download progress, pause/resume/cancel, pick media formats, or change the download speed limit.
---

# oma-qdl

Every command is headless, prints JSON on stdout, writes errors to stderr, and
exits 0 on success or 1 on failure. Pass `--json` if you like; output is JSON
either way.

```sh
oma-qdl active                    # running downloads with id, name, progress, speed, eta
oma-qdl queue                     # paused/failed/canceled items with kind and detail
oma-qdl history                   # history log entries
oma-qdl completed                 # completed entries, with the saved file path when known
oma-qdl snapshot                  # {active, queue, limit, history, completed} in one call
oma-qdl history-clear LINE        # remove an exact history line (all copies)
oma-qdl completed-clear LINE      # remove an exact completed line
oma-qdl add URL                   # aria2: HTTP(S), FTP, magnet, or a .torrent path
oma-qdl formats URL [--playlist]  # {id, ext, kind, label, fps, size, channels, language, is_default}; kind is video or audio
oma-qdl media URL [flags]         # yt-dlp media download
oma-qdl pause ID                  # ID from `active`; YTDLP-<pid> works too
oma-qdl resume ID
oma-qdl cancel ID
oma-qdl retry KIND VALUE           # KIND from `queue`; VALUE is job/detail
oma-qdl clear KIND VALUE
oma-qdl limit                     # current speed limit in bytes ("0" means unlimited)
oma-qdl setlimit SPEED             # e.g. 2M, 500K, 0; persists across daemon restarts
```

`snapshot` is the cheapest way to poll the whole state: one script call instead
of five. `setlimit` stores the normalized byte value and does not start an idle
daemon; the next daemon start applies it.

`media` flags, matching the TUI's media menu:

- `--playlist` — keep the whole playlist (default is a single video)
- `--video ID` / `--audio ID` — format IDs from `formats`; both together become `-f VIDEO+AUDIO`
- `--subs` — write and embed all English subtitles
- `--chapters` — embed chapters
- `--description` — write the video description
- `--dir PATH` — save folder (`~` is expanded; default `~/Downloads`)

Example:

```sh
oma-qdl formats 'https://example.org/watch?v=1' --playlist
oma-qdl media 'https://example.org/watch?v=1' --video 248 --audio 140 --subs --dir ~/Videos
```

`queue` rows appear in the TUI's order: failed media jobs, paused downloads,
errors, then canceled URLs. Use `job` as VALUE for a failed media job and
`detail` for everything else; the GUI does this for you. Batch management is a
GUI feature — call the single-item commands repeatedly from a script.

Prefer `active`/`queue` for state instead of reading `~/.local/share/qdl` files
directly. A failed command's stderr is the reason; report it to the user rather
than retrying in a loop.
