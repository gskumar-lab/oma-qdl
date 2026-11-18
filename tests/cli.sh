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

echo "CLI media commands OK"
