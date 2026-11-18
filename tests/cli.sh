#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
BIN="$ROOT/build/oma-qdl"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/downloader.sh" <<EOF
#!/bin/sh
case "\$2" in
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

export OMA_QDL_SCRIPT="$TMP/downloader.sh"
URL='https://example.org/watch?v=1'

"$BIN" formats "$URL" --playlist | jq -e '.ok == true and ((.data | length) == 2)' > /dev/null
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

echo "CLI media and management commands OK"
