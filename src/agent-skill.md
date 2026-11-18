---
name: oma-qdl
description: Queue and manage downloads on this machine through oma-qdl. Use when asked to download a URL/torrent or media, check download progress, pause/resume/cancel, or change the download speed limit.
---

# oma-qdl

Every command is headless, prints JSON on stdout, writes errors to stderr, and
exits 0 on success or 1 on failure. Pass `--json` if you like; output is JSON
either way.

```sh
oma-qdl active                    # running downloads with id, name, progress, speed, eta
oma-qdl queue                     # paused/failed/canceled items with kind and detail
oma-qdl history                   # history log entries
oma-qdl completed                 # completed log entries
oma-qdl add URL                   # aria2: HTTP(S), FTP, magnet, or a .torrent path
oma-qdl media URL                 # yt-dlp media download
oma-qdl pause ID                  # ID from `active`; YTDLP-<pid> works too
oma-qdl resume ID
oma-qdl cancel ID
oma-qdl retry KIND VALUE           # KIND from `queue`; VALUE is job/detail
oma-qdl clear KIND VALUE
oma-qdl limit                     # current global speed limit ("0" means unlimited)
oma-qdl setlimit SPEED             # e.g. 2M, 500K, 0
```

Prefer `active`/`queue` for state instead of reading `~/.local/share/qdl` files
directly. A failed command's stderr is the reason; report it to the user rather
than retrying in a loop.
