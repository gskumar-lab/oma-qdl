#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
BIN="$ROOT/build/simple-download-manager"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/downloader.sh" <<EOF
#!/bin/sh
case "\$2" in
  snapshot) echo '{"ok":true,"data":{"active":[],"queue":[],"limit":"0","history":[],"completed":[]}}' ;;
  formats) echo '{"ok":true,"data":[{"id":"248","kind":"video"},{"id":"140","kind":"audio"}]}' ;;
  media_options)
    printf '%s\n' "\$@" > "$TMP/args.txt"
    echo '{"ok":true}'
    ;;
  history_clear|completed_clear)
    printf '%s\n' "\$*" > "$TMP/action.txt"
    echo '{"ok":true}'
    ;;
  *) echo '{"ok":true}' ;;
esac
EOF
chmod +x "$TMP/downloader.sh"

export SDM_SCRIPT="$TMP/downloader.sh"
URL='https://example.org/watch?v=1'

"$BIN" formats "$URL" --playlist | jq -e '.ok == true and ((.data | length) == 2)' > /dev/null
"$BIN" snapshot | jq -e '.data.limit == "0" and (.data | has("active"))' > /dev/null
"$BIN" media "$URL" --playlist --subs --chapters --description --video 248 --audio 140 --dir "$TMP/Movies" \
  | jq -e '.ok == true' > /dev/null

cat > "$TMP/expected.txt" <<EOF
--json
media_options
$URL
true
248
140
true
true
true
$TMP/Movies
EOF
cmp "$TMP/expected.txt" "$TMP/args.txt"

"$BIN" history-clear '2026-11-18 12:00:00 | https://example.org/a' > /dev/null
cat > "$TMP/expected-action.txt" <<EOF
--json history_clear 2026-11-18 12:00:00 | https://example.org/a
EOF
cmp "$TMP/expected-action.txt" "$TMP/action.txt"

"$BIN" completed-clear '2026-11-18 12:02:00 | a.iso' > /dev/null
cat > "$TMP/expected-action.txt" <<EOF
--json completed_clear 2026-11-18 12:02:00 | a.iso
EOF
cmp "$TMP/expected-action.txt" "$TMP/action.txt"

"$BIN" --help | grep -q 'history-clear LINE | completed-clear LINE'

# The real script's format metadata powers the media pickers.
mkdir -p "$TMP/fakebin"
cat > "$TMP/formats.json" <<'EOF'
{
  "format_id": "137+140",
  "requested_formats": [{"format_id": "137"}, {"format_id": "140"}],
  "formats": [
    {
      "format_id": "137",
      "ext": "mp4",
      "format_note": "1080p",
      "width": 1920,
      "height": 1080,
      "fps": 60,
      "filesize": 104857600,
      "vcodec": "avc1.640028",
      "acodec": "none"
    },
    {
      "format_id": "140",
      "ext": "m4a",
      "format_note": "medium",
      "fps": null,
      "filesize": 4194304,
      "vcodec": "none",
      "acodec": "mp4a.40.2",
      "audio_channels": 2,
      "language": "en",
      "abr": 128,
      "asr": 44100
    }
  ]
}
EOF
jq -c '{_type: "playlist", entries: [.]}' "$TMP/formats.json" > "$TMP/playlist.json"
cat > "$TMP/fakebin/yt-dlp" <<EOF
#!/bin/sh
out=""
prev=""
for arg in "\$@"; do
  if [ "\$arg" = "--yes-playlist" ]; then
    cat "$TMP/playlist.json"
    exit 0
  fi
  if [ "\$prev" = "-P" ]; then out="\$arg"; fi
  prev="\$arg"
done
if [ -n "\$out" ]; then
  mkdir -p "\$out"
  printf 'video' > "\$out/My Video.mp4"
  printf 'subtitle' > "\$out/My Video.en.vtt"
  exit 0
fi
cat "$TMP/formats.json"
EOF
chmod +x "$TMP/fakebin/yt-dlp"

check_formats() {
  printf '%s\n' "$1" | jq -e '.ok == true and (.data | length) == 2' > /dev/null
  printf '%s\n' "$1" | jq -e \
    '.data[] | select(.id == "137") | (.kind == "video" and .fps == 60 and .size == 104857600 and .is_default == true and (.label | contains("60 fps")) and (.label | contains("100 MiB")))' > /dev/null
  printf '%s\n' "$1" | jq -e \
    '.data[] | select(.id == "140") | (.kind == "audio" and .channels == 2 and .language == "en" and .is_default == true and (.label | contains("2 ch")) and (.label | contains("128 kbps")) and (.label | contains("default")))' > /dev/null
}

FORMATS=$(PATH="$TMP/fakebin:$PATH" XDG_DATA_HOME="$TMP/data" \
  bash "$ROOT/data/integrated-downloader.sh" --json formats "$URL")
check_formats "$FORMATS"

# A playlist response wraps the first entry's formats; unwrap it.
PLAYLIST=$(PATH="$TMP/fakebin:$PATH" XDG_DATA_HOME="$TMP/data" \
  bash "$ROOT/data/integrated-downloader.sh" --json formats "$URL" true)
check_formats "$PLAYLIST"

# An input that is neither a URL nor a readable file is reported as a failure
# instead of quietly succeeding with nothing queued.
if XDG_DATA_HOME="$TMP/invalid-data" QDL_RPC_PORT=6898 \
  bash "$ROOT/data/integrated-downloader.sh" --json add 'not a url' \
  > "$TMP/add.out" 2> "$TMP/add.err"; then
  echo "add accepted an invalid URL" >&2
  exit 1
fi
grep -q 'No valid URLs or .torrent files found' "$TMP/add.err"

# Completed media entries use the real file name, and notifications are tagged
# so they replace each other instead of piling up.
cat > "$TMP/fakebin/notify-send" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$TMP/notifications.txt"
EOF
chmod +x "$TMP/fakebin/notify-send"

mkdir -p "$TMP/home"
HOME="$TMP/home" PATH="$TMP/fakebin:$PATH" XDG_DATA_HOME="$TMP/data" \
  bash "$ROOT/data/integrated-downloader.sh" --json media_options "$URL" \
  false "" "" false false false "$TMP/Movies" > /dev/null

i=0
while [ "$i" -lt 50 ] && ! grep -q 'My Video.mp4' "$TMP/data/qdl/completed.log" 2>/dev/null; do
  sleep 0.1
  i=$((i + 1))
done
grep -q '| My Video.mp4$' "$TMP/data/qdl/completed.log"
grep -q 'Download Complete My Video.mp4' "$TMP/notifications.txt"
grep -q 'x-canonical-private-synchronous:simple-download-manager-complete' "$TMP/notifications.txt"

# Completed entries expose the destination path recorded at completion time.
COMPLETED=$(XDG_DATA_HOME="$TMP/data" \
  bash "$ROOT/data/integrated-downloader.sh" --json completed)
printf '%s\n' "$COMPLETED" | jq -e --arg path "$TMP/Movies/My Video.mp4" \
  '.data[] | select(.text | endswith("My Video.mp4")) | .path == $path' > /dev/null

# One snapshot returns every section the GUI needs.
SNAPSHOT=$(XDG_DATA_HOME="$TMP/data" \
  bash "$ROOT/data/integrated-downloader.sh" --json snapshot)
printf '%s\n' "$SNAPSHOT" | jq -e \
  '.ok == true and (.data | has("active") and has("queue") and has("limit") and has("history") and has("completed"))' > /dev/null

# A yt-dlp job stopped in the background is paused, not silently "Downloading".
PAUSED_JOB="$TMP/data/qdl/yt-dlp/job_paused"
mkdir -p "$PAUSED_JOB/data"
bash -c 'exec -a yt-dlp sleep 30' &
PAUSED_PID=$!
sleep 0.2
kill -STOP "$PAUSED_PID"
printf '%s\n' "$PAUSED_PID" > "$PAUSED_JOB/pid"
printf '%s\n' 'https://example.org/paused' > "$PAUSED_JOB/url.txt"
printf 'Destination: /tmp/paused-video.mp4\n' > "$PAUSED_JOB/progress.log"
PAUSED_ACTIVE=$(XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" --json active)
printf '%s\n' "$PAUSED_ACTIVE" | jq -e --arg id "YTDLP-$PAUSED_PID" \
  '.data[] | select(.id == $id) | (.state == "paused" and .info == "Paused")' > /dev/null
CANCEL_OUT=$(XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" \
  --json cancel "YTDLP-$PAUSED_PID")
printf '%s\n' "$CANCEL_OUT" | jq -e '.ok == true' > /dev/null
i=0
while [ "$i" -lt 50 ]; do
  PAUSED_STATE=$(ps -o stat= -p "$PAUSED_PID" 2>/dev/null | tr -d '[:space:]')
  [ -z "$PAUSED_STATE" ] && break
  case "$PAUSED_STATE" in Z*) break ;; esac
  sleep 0.1
  i=$((i + 1))
done
case "$PAUSED_STATE" in
  ""|Z*) ;;
  *) echo "cancel did not stop a paused yt-dlp job" >&2; exit 1 ;;
esac
wait "$PAUSED_PID" 2>/dev/null || true
rm -rf "$PAUSED_JOB"

# Speed limits persist as normalized bytes and do not start an idle daemon.
# Use a spare RPC port so a real daemon on this machine cannot answer instead.
QDL_RPC_PORT=6899 XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" --json setlimit 1.5M > /dev/null
[ "$(cat "$TMP/data/qdl/speed_limit")" = "1572864" ]
QDL_RPC_PORT=6899 XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" --json limit \
  | jq -e '.data.limit == "1572864"' > /dev/null
QDL_RPC_PORT=6899 XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" --json setlimit 0 > /dev/null
QDL_RPC_PORT=6899 XDG_DATA_HOME="$TMP/data" bash "$ROOT/data/integrated-downloader.sh" --json limit \
  | jq -e '.data.limit == "0"' > /dev/null

# Dependency status and verification commands work in both the binary and script.
"$BIN" deps verify | jq -e '.ok == true and (.data.dependencies | length) == 7' > /dev/null
"$BIN" --debug snapshot 2>"$TMP/debug.log" | jq -e '.ok == true' > /dev/null
grep -q 'CMD ok: --json snapshot' "$TMP/debug.log"
XDG_DATA_HOME="$TMP/xdg" "$BIN" logs | jq -e '.ok == true and (.data.lines | length) >= 1' > /dev/null
XDG_DATA_HOME="$TMP/xdg" "$BIN" logs --clear | jq -e '.ok == true and .cleared == true' > /dev/null
bash "$ROOT/data/integrated-downloader.sh" --json deps | jq -e '.ok == true and (.data.dependencies | length) == 7' > /dev/null
if PATH="$TMP/fakebin" bash "$ROOT/data/integrated-downloader.sh" --check-deps > /dev/null 2>&1; then
  echo "--check-deps should fail when required dependencies are missing" >&2
  exit 1
fi

echo "CLI media and management commands OK"
