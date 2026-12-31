#!/bin/bash

# ==========================================
# CONFIGURATION & INITIALIZATION
# ==========================================
# Patched rewrite of 3.0.1. See README.md in this directory.
VERSION="3.7.0"
QDL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/qdl"
TEMP_DIR="$QDL_DIR/temp"
YT_TMP_BASE="$QDL_DIR/yt-dlp"
DL_DIR="${QDL_DOWNLOAD_DIR:-$HOME/Downloads}"
DL_DIR="${DL_DIR/#\~/$HOME}"
MAX_CONCURRENT="${QDL_MAX_CONCURRENT:-3}"
if ! [[ "$MAX_CONCURRENT" =~ ^[0-9]+$ ]] || ((MAX_CONCURRENT < 1)); then
    MAX_CONCURRENT=3
elif ((MAX_CONCURRENT > 10)); then
    MAX_CONCURRENT=10
fi
COOKIES_BROWSER="${QDL_COOKIES_BROWSER:-}"
[[ "$COOKIES_BROWSER" == "none" ]] && COOKIES_BROWSER=""
PROXY_URL="${QDL_PROXY_URL:-}"

SESSION_FILE="$QDL_DIR/session.txt"
HISTORY_FILE="$QDL_DIR/history.log"
CANCELED_FILE="$QDL_DIR/canceled.txt"
COMPLETED_FILE="$QDL_DIR/completed.log"
COMPLETED_PATHS_FILE="$QDL_DIR/completed_paths.log"
SPEED_LIMIT_FILE="$QDL_DIR/speed_limit"
HOOK_SCRIPT="$QDL_DIR/on_complete.sh"

RPC_SECRET="${QDL_RPC_SECRET:-qdl-secret-123}"
RPC_PORT="${QDL_RPC_PORT:-6800}"

mkdir -p "$QDL_DIR" "$TEMP_DIR" "$YT_TMP_BASE" "$DL_DIR"
touch "$SESSION_FILE" "$HISTORY_FILE" "$CANCELED_FILE" "$COMPLETED_FILE" "$COMPLETED_PATHS_FILE"

export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:-} --height=12 --border=rounded --color=border:cyan --info=hidden --ansi"

# Keep notifications tidy: one app identity, and the canonical hint makes a new
# notification replace the previous one of the same kind instead of stacking.
notify() {
    local tag="$1" summary="$2" body="${3:-}"
    command -v notify-send &> /dev/null || return 0
    notify-send --app-name=simple-download-manager --icon=simple-download-manager --expire-time=5000 \
        --hint="string:x-canonical-private-synchronous:simple-download-manager-$tag" \
        "$summary" "$body"
}

# ==========================================
# HELPER FUNCTIONS: SETUP & DAEMON
# ==========================================
run_privileged() {
    if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        echo "Root privileges are required to run: $*" >&2
        return 1
    fi
}

detect_distro_family() {
    local distro="" distro_like=""
    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        distro="${ID:-}"
        distro_like="${ID_LIKE:-}"
    fi

    if [[ "$distro" == *"arch"* || "$distro_like" == *"arch"* || -f /etc/arch-release ]] && command -v pacman >/dev/null 2>&1; then
        echo "arch"
    elif [[ "$distro" =~ ^(debian|ubuntu|linuxmint|pop|elementary|zorin|kali|neon)$ || "$distro_like" =~ (debian|ubuntu) || -f /etc/debian_version ]] && command -v apt-get >/dev/null 2>&1; then
        echo "debian"
    elif [[ "$distro" =~ ^(fedora|rhel|centos|rocky|almalinux)$ || "$distro_like" =~ (fedora|rhel) || -f /etc/fedora-release || -f /etc/redhat-release ]] && command -v dnf >/dev/null 2>&1; then
        echo "fedora"
    elif [[ "$distro" == *"suse"* || "$distro_like" == *"suse"* || -f /etc/SuSE-release ]] && command -v zypper >/dev/null 2>&1; then
        echo "suse"
    else
        echo "unknown"
    fi
}

find_dep_executable() {
    local dep_id="$1"
    if [[ "$dep_id" == "js-runtime" ]]; then
        local candidate
        for candidate in node nodejs deno; do
            if command -v "$candidate" >/dev/null 2>&1; then
                command -v "$candidate"
                return 0
            fi
        done
        return 1
    fi
    command -v "$dep_id" 2>/dev/null
}

dep_package_for_distro() {
    local dep_id="$1" family="$2"
    case "$family:$dep_id" in
        arch:aria2c) echo "aria2" ;;
        arch:yt-dlp) echo "yt-dlp" ;;
        arch:ffmpeg) echo "ffmpeg" ;;
        arch:jq) echo "jq" ;;
        arch:curl) echo "curl" ;;
        arch:fzf) echo "fzf" ;;
        arch:notify-send) echo "libnotify" ;;
        arch:js-runtime) echo "nodejs" ;;

        debian:aria2c) echo "aria2" ;;
        debian:ffmpeg) echo "ffmpeg" ;;
        debian:jq) echo "jq" ;;
        debian:curl) echo "curl" ;;
        debian:fzf) echo "fzf" ;;
        debian:notify-send) echo "libnotify-bin" ;;
        debian:js-runtime) echo "nodejs" ;;

        fedora:aria2c) echo "aria2" ;;
        fedora:ffmpeg)
            if dnf list available ffmpeg >/dev/null 2>&1 || rpm -q ffmpeg >/dev/null 2>&1; then
                echo "ffmpeg"
            else
                echo "ffmpeg-free"
            fi ;;
        fedora:jq) echo "jq" ;;
        fedora:curl) echo "curl" ;;
        fedora:fzf) echo "fzf" ;;
        fedora:notify-send) echo "libnotify" ;;
        fedora:js-runtime) echo "nodejs" ;;

        suse:aria2c) echo "aria2" ;;
        suse:ffmpeg) echo "ffmpeg" ;;
        suse:jq) echo "jq" ;;
        suse:curl) echo "curl" ;;
        suse:fzf) echo "fzf" ;;
        suse:notify-send) echo "libnotify-tools" ;;
        suse:js-runtime) echo "nodejs" ;;
    esac
}

install_latest_ytdlp_binary() {
    local arch asset_url
    if ! command -v curl >/dev/null 2>&1; then
        echo "curl is required to download yt-dlp." >&2
        return 1
    fi
    if [[ -x /usr/local/bin/yt-dlp ]]; then
        run_privileged /usr/local/bin/yt-dlp -U && return 0 || true
    fi
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64) asset_url="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux" ;;
        aarch64|arm64) asset_url="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_linux_aarch64" ;;
        *) asset_url="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp" ;;
    esac
    run_privileged curl -fsSL "$asset_url" -o /usr/local/bin/yt-dlp || return 1
    run_privileged chmod a+rx /usr/local/bin/yt-dlp || return 1
}

# Dependency table: id|label|required
DEP_SPECS=(
    "aria2c|Core downloader (HTTP, magnet, torrent)|true"
    "yt-dlp|Media downloader|true"
    "ffmpeg|Audio/video stream merging|true"
    "jq|JSON processor for downloader script|true"
    "curl|HTTP client for aria2 RPC|true"
    "fzf|Interactive TUI menus|false"
    "notify-send|Desktop notifications|false"
    "js-runtime|JavaScript runtime for yt-dlp (node/deno)|false"
)

print_dependency_status() {
    local missing_req=0 missing_opt=0 spec id role req path status_text
    for spec in "${DEP_SPECS[@]}"; do
        IFS='|' read -r id role req <<< "$spec"
        if path="$(find_dep_executable "$id")"; then
            status_text="OK ($path)"
        else
            status_text="MISSING"
            if [[ "$req" == "true" ]]; then
                ((missing_req++))
            else
                ((missing_opt++))
            fi
        fi
        printf "%-12s %-10s %-12s %s\n" "$id" "$([[ "$req" == "true" ]] && echo "required" || echo "optional")" "$status_text" "$role"
    done
    return $((missing_req > 0 ? 1 : 0))
}

json_deps_status() {
    local spec id role req path installed missing_req=0 missing_opt=0 items="" sep=""
    for spec in "${DEP_SPECS[@]}"; do
        IFS='|' read -r id role req <<< "$spec"
        if path="$(find_dep_executable "$id")"; then
            installed=true
        else
            path=""
            installed=false
            if [[ "$req" == "true" ]]; then
                ((missing_req++))
            else
                ((missing_opt++))
            fi
        fi
        items+="${sep}{\"id\":\"${id}\",\"command\":\"${id}\",\"role\":\"${role}\",\"required\":${req},\"installed\":${installed},\"path\":\"${path}\"}"
        sep=","
    done
    local ready=true
    ((missing_req > 0)) && ready=false
    printf '{"ok":true,"data":{"ready":%s,"missingRequired":%d,"missingOptional":%d,"dependencies":[%s]}}\n' \
        "$ready" "$missing_req" "$missing_opt" "$items"
}

install_missing_deps() {
    local auto_yes="${1:-false}"
    local missing_ids=() missing_pkgs=() need_ytdlp_bin=false
    local spec id role req pkg family

    for spec in "${DEP_SPECS[@]}"; do
        IFS='|' read -r id role req <<< "$spec"
        if ! find_dep_executable "$id" >/dev/null 2>&1; then
            missing_ids+=("$id")
        fi
    done

    if [[ ${#missing_ids[@]} -eq 0 ]]; then
        echo "All dependencies are already installed."
        return 0
    fi

    family="$(detect_distro_family)"
    if [[ "$family" == "unknown" ]]; then
        echo "Unsupported distribution for automatic install. Missing: ${missing_ids[*]}" >&2
        return 1
    fi

    for id in "${missing_ids[@]}"; do
        if [[ "$id" == "yt-dlp" ]]; then
            need_ytdlp_bin=true
            # curl is needed to fetch the official yt-dlp binary
            if ! find_dep_executable "curl" >/dev/null 2>&1; then
                pkg="$(dep_package_for_distro "curl" "$family")"
                [[ -n "$pkg" ]] && missing_pkgs+=("$pkg")
            fi
            continue
        fi
        pkg="$(dep_package_for_distro "$id" "$family")"
        [[ -n "$pkg" ]] && missing_pkgs+=("$pkg")
    done

    if [[ "$auto_yes" != "true" ]]; then
        echo "Missing dependencies: ${missing_ids[*]}"
        echo -n "Install them now ($family)? [y/N]: "
        read -r reply
        [[ "$reply" =~ ^[Yy]$ ]] || return 1
    fi

    if [[ ${#missing_pkgs[@]} -gt 0 ]]; then
        case "$family" in
            arch)
                run_privileged pacman -S --needed --noconfirm "${missing_pkgs[@]}" || return 1 ;;
            debian)
                run_privileged apt-get update || return 1
                run_privileged apt-get install -y "${missing_pkgs[@]}" || return 1 ;;
            fedora)
                run_privileged dnf install -y "${missing_pkgs[@]}" || return 1 ;;
            suse)
                run_privileged zypper install -y "${missing_pkgs[@]}" || return 1 ;;
        esac
    fi

    if [[ "$need_ytdlp_bin" == "true" ]]; then
        install_latest_ytdlp_binary || return 1
    fi

    hash -r
    print_dependency_status
}

check_dependencies() {
    local missing_tui=()
    local cmd
    for cmd in aria2c fzf curl jq yt-dlp ffmpeg; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_tui+=("$cmd")
        fi
    done

    if [[ ${#missing_tui[@]} -gt 0 ]]; then
        echo "⚠️ Missing dependencies detected: ${missing_tui[*]}"
        if ! install_missing_deps false; then
            echo "❌ Please install missing dependencies via your package manager."
            exit 1
        fi
    fi
}

# Move a single item into a directory without ever overwriting/deleting an
# existing file. Conflicting names get " (2)", " (3)", ... appended.
safe_move_item() {
    local src="$1" dest_dir="$2" name dest base ext n
    name=$(basename "$src")
    dest="$dest_dir/$name"
    if [[ -e "$dest" ]]; then
        case "$name" in
            .*)    base="$name"; ext="" ;;
            *.*)   base="${name%.*}"; ext=".${name##*.}" ;;
            *)     base="$name"; ext="" ;;
        esac
        n=2
        while [[ -e "$dest_dir/$base ($n)$ext" ]]; do n=$((n + 1)); done
        dest="$dest_dir/$base ($n)$ext"
    fi
    if mv -- "$src" "$dest"; then
        # Callers use the printed destination to record where the file landed.
        printf '%s\n' "$dest"
    else
        return 1
    fi
}

generate_hook_script() {
    cat << EOF > "$HOOK_SCRIPT"
#!/bin/bash
GID="\$1"
NUM="\$2"
FILE="\$3"

if [ "\$NUM" -gt 0 ] && [ -e "\$FILE" ]; then
    REL_PATH="\${FILE#$TEMP_DIR/}"
    RAND_HASH=\$(echo "\$REL_PATH" | cut -d'/' -f1)
    ISOLATED_DIR="$TEMP_DIR/\$RAND_HASH"

    ITEM_COUNT=\$(find "\$ISOLATED_DIR" -mindepth 1 -maxdepth 1 | wc -l)
    ITEM_TO_MOVE=\$(find "\$ISOLATED_DIR" -mindepth 1 -maxdepth 1 | head -n 1)
    BASENAME=\$(basename "\$ITEM_TO_MOVE")

    if [ "\$ITEM_COUNT" -gt 1 ]; then LOG_NAME="\$BASENAME (+ \$((\$ITEM_COUNT - 1)) more)"; else LOG_NAME="\$BASENAME"; fi

    # Move everything (including dotfiles), renaming on conflicts so a file
    # already in the destination is never overwritten and the source never
    # silently deleted.
    shopt -s dotglob nullglob
    MOVE_FAILED=0
    FIRST_DEST=""
    for SRC in "\$ISOLATED_DIR"/*; do
        [ -e "\$SRC" ] || continue
        NAME=\$(basename "\$SRC")
        DEST="$DL_DIR/\$NAME"
        if [ -e "\$DEST" ]; then
            case "\$NAME" in
                .*)    BASE="\$NAME"; EXT="" ;;
                *.*)   BASE="\${NAME%.*}"; EXT=".\${NAME##*.}" ;;
                *)     BASE="\$NAME"; EXT="" ;;
            esac
            N=2
            while [ -e "$DL_DIR/\${BASE} (\${N})\${EXT}" ]; do N=\$((N + 1)); done
            DEST="$DL_DIR/\${BASE} (\${N})\${EXT}"
        fi
        if mv -- "\$SRC" "\$DEST"; then
            [ -z "\$FIRST_DEST" ] && FIRST_DEST="\$DEST"
        else
            MOVE_FAILED=1
        fi
    done
    shopt -u dotglob nullglob

    # Only remove the staging directory if every item moved successfully.
    if [ "\$MOVE_FAILED" -eq 0 ]; then
        rm -rf "\$ISOLATED_DIR"
    fi

    LOG_LINE="\$(date '+%Y-%m-%d %H:%M:%S') | \$LOG_NAME"
    echo "\$LOG_LINE" >> "$COMPLETED_FILE"
    [ -n "\$FIRST_DEST" ] && printf '%s\t%s\n' "\$LOG_LINE" "\$FIRST_DEST" >> "$COMPLETED_PATHS_FILE"
    if command -v notify-send &> /dev/null; then
        notify-send --app-name=simple-download-manager --icon=simple-download-manager --expire-time=5000 --hint="string:x-canonical-private-synchronous:simple-download-manager-complete" "Download Complete" "\$LOG_NAME"
    fi
fi

# Shut down only when there is nothing active or waiting. Stopped entries
# (including old failures) must not keep the daemon alive forever.
ACTIVE=\$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellActive", "params":["token:$RPC_SECRET"]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result // [] | length')
WAITING=\$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellWaiting", "params":["token:$RPC_SECRET", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '[.result[]? | select(.status == "waiting")] | length')

if [[ "\${ACTIVE:-0}" -eq 0 && "\${WAITING:-0}" -eq 0 ]]; then
    curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.shutdown", "params":["token:$RPC_SECRET"]}' "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
fi
EOF
    chmod +x "$HOOK_SCRIPT"
}

is_daemon_running() {
    curl -s --connect-timeout 1 \
        -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.getVersion", "params":["token:'"$RPC_SECRET"'"]}' \
        "http://localhost:$RPC_PORT/jsonrpc" 2>/dev/null | grep -q '"result"'
}

start_daemon() {
    # Make sure the completion hook exists even when invoked from a CLI flag
    # path (-a) before the TUI has ever been launched.
    generate_hook_script
    local aria_args=(
        --dir="$TEMP_DIR"
        --input-file="$SESSION_FILE"
        --save-session="$SESSION_FILE"
        --save-session-interval=10
        --enable-rpc=true
        --rpc-listen-port="$RPC_PORT"
        --rpc-secret="$RPC_SECRET"
        --on-download-complete="$HOOK_SCRIPT"
        --max-concurrent-downloads="$MAX_CONCURRENT"
        --split=8
        --max-connection-per-server=8
        --min-split-size=1M
        --connect-timeout=15
        --timeout=30
        --max-tries=5
        --retry-wait=3
        --enable-dht=true
        --bt-enable-lpd=true
        --seed-time=0
        --quiet=true
    )
    [[ -n "$PROXY_URL" ]] && aria_args+=(--all-proxy="$PROXY_URL")
    setsid aria2c "${aria_args[@]}" < /dev/null > "$QDL_DIR/aria2.log" 2>&1 &
    for _ in {1..20}; do
        if is_daemon_running; then
            # Re-apply the saved limit: aria2 does not remember it across runs.
            apply_limit_to_daemon "$(read_saved_limit)"
            return 0
        fi
        sleep 0.2
    done
}

check_daemon_shutdown() {
    if is_daemon_running; then
        local active_count waiting_count
        active_count=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellActive", "params":["token:'"$RPC_SECRET"'"]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result // [] | length')
        waiting_count=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellWaiting", "params":["token:'"$RPC_SECRET"'", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '[.result[]? | select(.status == "waiting")] | length')

        if [[ "${active_count:-0}" -eq 0 && "${waiting_count:-0}" -eq 0 ]]; then
            curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.shutdown", "params":["token:'"$RPC_SECRET"'"]}' "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
        fi
    fi
}

cleanup_screen() {
    tput rmcup 2>/dev/null
    return 0
}

# Track yt-dlp jobs by a recorded PID instead of fragile pgrep matching.
get_ytdlp_pid() {
    local d="$1" pidfile="$d/pid" pid
    [[ -f "$pidfile" ]] || return 1
    pid=$(cat "$pidfile" 2>/dev/null)
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    kill -0 "$pid" 2>/dev/null || return 1
    grep -qa 'yt-dlp' "/proc/$pid/cmdline" 2>/dev/null || return 1
    printf '%s\n' "$pid"
}

# ==========================================
# HELPER FUNCTIONS: DOWNLOAD LOGIC
# ==========================================
add_standard_download() {
    local input="$1"
    local url_list url

    # Strip terminal auto-quoting
    input="${input#\'}"; input="${input%\'}"; input="${input#\"}"; input="${input%\"}"
    if [[ -f "$input" && "$input" != *.torrent ]]; then url_list=$(tr -d '\r' < "$input"); else url_list="$input"; fi

    local added_count=0
    if ! is_daemon_running; then start_daemon; fi

    # Read line by line so torrent paths / URLs containing spaces survive.
    while IFS= read -r url; do
        [[ -z "$url" ]] && continue
        if [[ "$url" =~ ^(https?|ftp|magnet): || ( -f "$url" && "$url" == *.torrent ) ]]; then
            echo "$(date '+%Y-%m-%d %H:%M:%S') | $url" >> "$HISTORY_FILE"
            local rand_hash=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 8)
            local target_dir="$TEMP_DIR/$rand_hash"
            local payload

            if [[ -f "$url" && "$url" == *.torrent ]]; then
                local b64=$(base64 -w 0 < "$url")
                payload=$(jq -n --arg token "token:$RPC_SECRET" --arg b64 "$b64" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addTorrent", "params":[$token, $b64, [], {"dir": $dir}]}')
            else
                payload=$(jq -n --arg token "token:$RPC_SECRET" --arg u "$url" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addUri", "params":[$token, [$u], {"dir": $dir}]}')
            fi
            response=$(curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc")
            if printf '%s' "$response" | jq -e 'has("result")' > /dev/null 2>&1; then
                ((added_count++))
            fi
        fi
    done <<< "$url_list"

    if [[ "$added_count" -gt 0 ]]; then
        echo -e "\n✔ Added $added_count standard download(s) to queue."
        if command -v notify-send &> /dev/null; then notify queue "Added to queue" "$added_count download(s) started."; fi
        sleep 1
        return 0
    fi
    echo -e "\n✖ No valid URLs or .torrent files found."
    sleep 1
    return 1
}

run_ytdlp_download() {
    local tmp_dir="$1"
    local url save_path file move_failed=0 name display_name="" display_path="" media_count=0 log_name log_line
    url=$(cat "$tmp_dir/url.txt")
    save_path=$(cat "$tmp_dir/save_path.txt")

    cd "$tmp_dir/data" || return
    # `exec` in cmd.sh replaces bash with yt-dlp, so the recorded PID is the
    # real yt-dlp process (SIGSTOP/SIGCONT/SIGTERM work as expected).
    bash "$tmp_dir/cmd.sh" > "$tmp_dir/progress.log" 2>&1 &
    local ytdlp_pid=$!
    printf '%s\n' "$ytdlp_pid" > "$tmp_dir/pid"
    wait "$ytdlp_pid"
    local exit_code=$?

    if [ $exit_code -eq 0 ]; then
        shopt -s dotglob nullglob
        for file in "$tmp_dir/data/"*; do
            name=$(basename "$file")
            local destination
            if destination=$(safe_move_item "$file" "$save_path"); then
                # Sidecars (subtitles, descriptions, thumbnails) must not hide
                # the actual media file name in the Completed list.
                case "$name" in
                    *.vtt|*.srt|*.ass|*.description|*.json|*.jpg|*.jpeg|*.png|*.webp) ;;
                    *) media_count=$((media_count + 1))
                       if [[ -z "$display_name" ]]; then
                           display_name="$name"
                           display_path="$destination"
                       fi ;;
                esac
            else
                move_failed=1
            fi
        done
        shopt -u dotglob nullglob

        # Keep leftovers if anything could not be moved, for manual recovery.
        # Leave the directory before deleting it so later commands do not run
        # with a removed working directory.
        cd "$QDL_DIR" || cd /
        [[ $move_failed -eq 0 ]] && rm -rf "$tmp_dir"

        log_name="$display_name"
        [[ -z "$log_name" ]] && log_name="[YT-DLP] Video Processed"
        [[ $media_count -gt 1 ]] && log_name="$log_name (+ $((media_count - 1)) more)"
        log_line="$(date '+%Y-%m-%d %H:%M:%S') | $log_name"
        echo "$log_line" >> "$COMPLETED_FILE"
        [[ -n "$display_path" ]] && printf '%s\t%s\n' "$log_line" "$display_path" >> "$COMPLETED_PATHS_FILE"
        notify complete "Download Complete" "$log_name"
    fi
}

new_job_id() {
    printf 'job_%s_%s\n' "$(date +%s)" "$(tr -dc A-Za-z0-9 </dev/urandom | head -c 6)"
}

write_cmd_script() {
    local tmp_dir="$1"; shift
    { printf 'exec '; printf '%q ' "$@"; printf '\n'; } > "$tmp_dir/cmd.sh"
}

ytdlp_extra_args() {
    YTDLP_EXTRA_ARGS=(--socket-timeout 20 --retries 5 --fragment-retries 5)
    [[ -n "$COOKIES_BROWSER" ]] && YTDLP_EXTRA_ARGS+=(--cookies-from-browser "$COOKIES_BROWSER")
    [[ -n "$PROXY_URL" ]] && YTDLP_EXTRA_ARGS+=(--proxy "$PROXY_URL")
}

add_ytdlp_cli_default() {
    local url="$1"
    local save_path="$DL_DIR"

    local job_id=$(new_job_id)
    local tmp_dir="$YT_TMP_BASE/$job_id"
    mkdir -p "$tmp_dir/data" "$save_path"

    ytdlp_extra_args
    local cmd=(yt-dlp -4 --newline --no-colors "${YTDLP_EXTRA_ARGS[@]}" -P "$tmp_dir/data" "$url")

    echo "$url" > "$tmp_dir/url.txt"; echo "$save_path" > "$tmp_dir/save_path.txt"
    write_cmd_script "$tmp_dir" "${cmd[@]}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $url" >> "$HISTORY_FILE"

    run_ytdlp_download "$tmp_dir" & disown "$!"
    echo "✅ Media Download started in background: $url"
}

# Same option set as the TUI's media menu, driven by the headless API.
add_ytdlp_configured() {
    local url="$1" playlist="$2" video="$3" audio="$4" subs="$5" chapters="$6" description="$7" save_path="$8"
    [[ -z "$save_path" ]] && save_path="$DL_DIR"
    save_path="${save_path/#\~/$HOME}"
    mkdir -p "$save_path" || json_fail "Cannot create folder: $save_path"

    local job_id=$(new_job_id)
    local tmp_dir="$YT_TMP_BASE/$job_id"
    mkdir -p "$tmp_dir/data"

    ytdlp_extra_args
    local cmd=(yt-dlp -4 --newline --no-colors "${YTDLP_EXTRA_ARGS[@]}")
    if [[ "$playlist" == "true" || "$playlist" == "1" ]]; then cmd+=(--yes-playlist); else cmd+=(--no-playlist); fi
    cmd+=(-P "$tmp_dir/data")
    if [[ -n "$video" && -n "$audio" ]]; then cmd+=(-f "${video}+${audio}")
    elif [[ -n "$video" ]]; then cmd+=(-f "$video")
    elif [[ -n "$audio" ]]; then cmd+=(-f "$audio"); fi
    [[ "$subs" == "true" || "$subs" == "1" ]] && cmd+=(--write-subs --embed-subs --sub-langs "all,en")
    [[ "$chapters" == "true" || "$chapters" == "1" ]] && cmd+=(--embed-chapters)
    [[ "$description" == "true" || "$description" == "1" ]] && cmd+=(--write-description)
    cmd+=("$url")

    echo "$url" > "$tmp_dir/url.txt"; echo "$save_path" > "$tmp_dir/save_path.txt"
    write_cmd_script "$tmp_dir" "${cmd[@]}"
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $url" >> "$HISTORY_FILE"

    run_ytdlp_download "$tmp_dir" & disown "$!"
}

# ==========================================
# HELPER FUNCTIONS: LIST QUEUES
# ==========================================
show_active_tasks() {
    # Aria2 tasks
    local resp=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellActive", "params":["token:'"$RPC_SECRET"'"]}' "http://localhost:$RPC_PORT/jsonrpc")
    local count=$(echo "$resp" | jq -r '.result // [] | length')

    local aria_out=""
    if [[ "$count" != "0" && -n "$count" ]]; then
        aria_out=$(echo "$resp" | jq -r '.result // [] | .[] |
        (.totalLength | tonumber) as $t | (.completedLength | tonumber) as $c | (.downloadSpeed | tonumber) as $s |
        (if $t > 0 then ($c / $t * 100) else 0 end) as $pct |
        ($pct / 5 | floor) as $filled_count |
        (20 - $filled_count) as $empty_count |
        ([range($filled_count) | "█"] | join("")) as $bar_fill |
        ([range($empty_count) | "░"] | join("")) as $bar_empty |
        "\u001b[32m\($bar_fill)\u001b[90m\($bar_empty)\u001b[0m" as $bar |
        ($s / 1024) as $spd_kb | (if $spd_kb >= 1024 then "\($spd_kb / 1024 * 10 | round / 10) MB/s" else "\($spd_kb * 10 | round / 10) KB/s" end) as $spd_raw |
        "\u001b[36m\($spd_raw)\u001b[0m" as $spd_fmt |
        (if $s > 0 and $t > 0 then ((($t - $c) / $s) | floor) else 0 end) as $eta_s |
        (if $t == 0 then "N/A" elif $eta_s == 0 then "0s" elif $eta_s > 3600 then "\($eta_s / 3600 | floor)h \(($eta_s % 3600) / 60 | floor)m" else "\($eta_s / 60 | floor)m \($eta_s % 60)s" end) as $eta_raw |
        "\u001b[33m\($eta_raw)\u001b[0m" as $eta_fmt |
        (if (.files[0].path // "") != "" then (.files[0].path | split("/") | last) elif (.bittorrent.info.name // "") != "" then .bittorrent.info.name else "Metadata Pending..." end) as $raw_name |
        (if ($raw_name | length) > 35 then ($raw_name[0:32] + "...") else $raw_name end) as $name |
        "\u001b[35m\(.gid)\u001b[0m\t│\t\($bar) \($pct | floor)%\t│\t\($spd_fmt)\t│\tETA: \($eta_fmt)\t│\t\($name)"')
    fi

    # YT-DLP Tasks
    local yt_out=""
    shopt -s nullglob
    for d in "$YT_TMP_BASE"/job_*; do
        local pid
        pid=$(get_ytdlp_pid "$d") || continue
        local pct="0" spd="N/A" eta="N/A" name="Metadata Pending..."

        if [[ -f "$d/progress.log" ]]; then
            local dest=$(grep "^\[download\] Destination:" "$d/progress.log" | tail -n 1 | sed 's/.*Destination: //')
            if [[ -n "$dest" ]]; then name=$(basename "$dest"); else name=$(cat "$d/url.txt" 2>/dev/null | sed -E 's/.*(v=|be\/)([a-zA-Z0-9_-]+).*/\2/'); fi

            local latest=$(grep "^\[download\].*%" "$d/progress.log" | tail -n 1)
            if [[ -n "$latest" ]]; then
                pct=$(echo "$latest" | sed -n 's/.* \([0-9.]*\)%.*/\1/p')
                spd=$(echo "$latest" | sed -n 's/.*at \([^ ]*\).*/\1/p')
                eta=$(echo "$latest" | sed -n 's/.*ETA \([^ ]*\).*/\1/p')
            fi
        fi

        [[ -z "$pct" ]] && pct="0"
        [[ -z "$spd" ]] && spd="N/A"
        [[ -z "$eta" ]] && eta="N/A"

        local int_pct=${pct%.*}
        [[ -z "$int_pct" ]] && int_pct=0
        local filled=$(( int_pct / 5 ))
        local empty=$(( 20 - filled ))

        local bar_fill="" bar_empty=""
        for ((i=0; i<filled; i++)); do bar_fill+="█"; done
        for ((i=0; i<empty; i++)); do bar_empty+="░"; done

        [[ ${#name} -gt 35 ]] && name="${name:0:32}..."

        yt_out+="\u001b[35mYTDLP-$pid\u001b[0m\t│\t\u001b[32m${bar_fill}\u001b[90m${bar_empty}\u001b[0m ${int_pct}%\t│\t\u001b[36m${spd}\u001b[0m\t│\tETA: \u001b[33m${eta}\u001b[0m\t│\t${name}\n"
    done
    shopt -u nullglob

    if [[ -n "$aria_out" || -n "$yt_out" ]]; then
        { [[ -n "$aria_out" ]] && echo -e "$aria_out"; [[ -n "$yt_out" ]] && echo -e "$yt_out"; } | column -t -s $'\t'
    else
        echo "No active downloads..."
    fi
}

show_incomplete_tasks() {
    local paused failed canceled
    paused=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellWaiting", "params":["token:'"$RPC_SECRET"'", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result // [] | .[]? | select(.status == "paused") | (if (.files[0]?.path // "") != "" then (.files[0].path | split("/") | last) else "Unknown" end) as $name | "[PAUSED] \(.gid) | \($name)"')
    failed=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStopped", "params":["token:'"$RPC_SECRET"'", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result // [] | .[]? | select((.errorCode | tonumber) != 0) | (if (.files[0]?.path // "") != "" then (.files[0].path | split("/") | last) else "Unknown" end) as $name | "[ERROR] \(.gid) | \($name)"')
    canceled=$(awk '{print "[CANCELED] " $0}' "$CANCELED_FILE" 2>/dev/null)

    shopt -s nullglob
    for d in "$YT_TMP_BASE"/job_*; do
        if [[ -d "$d" ]] && ! get_ytdlp_pid "$d" >/dev/null; then
            local u=$(cat "$d/url.txt" 2>/dev/null)
            echo "[YTDLP-FAIL] $(basename "$d") | $u"
        fi
    done
    shopt -u nullglob

    [[ -n "$paused" ]] && echo "$paused"
    [[ -n "$failed" ]] && echo "$failed"
    [[ -n "$canceled" ]] && echo "$canceled"
}

# ==========================================
# HEADLESS API (used by simple-download-manager and by agents)
# ==========================================
json_fail() {
    echo "${1:-Unknown error}" >&2
    exit 1
}

json_ok() {
    jq -n --argjson data "$1" '{ok: true, data: $data}'
}

json_done() {
    echo '{"ok": true}'
}

# Formats come from yt-dlp's own JSON (-J), not from parsing its table. The
# first item of a playlist describes the formats available for the whole set.
json_formats() {
    local url="$1" playlist="$2" raw result
    ytdlp_extra_args
    if [[ "$playlist" == "true" || "$playlist" == "1" ]]; then
        raw=$(yt-dlp -4 -J "${YTDLP_EXTRA_ARGS[@]}" --yes-playlist --playlist-items 1 "$url" 2>/dev/null)
    else
        raw=$(yt-dlp -4 -J "${YTDLP_EXTRA_ARGS[@]}" --no-playlist "$url" 2>/dev/null)
    fi
    [[ -z "$raw" ]] && json_fail "Could not fetch formats for this URL"

    # With --playlist-items 1 yt-dlp still returns a playlist object; the first
    # entry carries the formats that apply to the whole playlist.
    raw=$(printf '%s\n' "$raw" | jq -c 'if ._type == "playlist" then (.entries[0] // {}) else . end')

    result=$(printf '%s\n' "$raw" | jq -c '
        . as $root
        | ($root.format_id // "" | tostring) as $selected
        | [($root.requested_formats // [])[]? | (.format_id // "" | tostring)] as $requested
        | [($root.formats // [])[] |
            select(.format_id != null)
            | select(((.format_note // "") | ascii_downcase | contains("storyboard")) | not)
            | . as $f
            | (($f.format_id | tostring) == $selected
               or (($requested | index(($f.format_id | tostring))) != null)) as $is_default
            | (($f.filesize // $f.filesize_approx // 0) | tonumber) as $size
            | {
                id: ($f.format_id | tostring),
                ext: ($f.ext // ""),
                kind: (if (($f.vcodec // "none") == "none" and ($f.acodec // "none") != "none") then "audio"
                       else "video" end),
                fps: (($f.fps // 0) | tonumber),
                size: $size,
                channels: (($f.audio_channels // 0) | tonumber),
                language: ($f.language // ""),
                abr: (($f.abr // 0) | tonumber),
                tbr: (($f.tbr // 0) | tonumber),
                asr: (($f.asr // 0) | tonumber),
                is_default: $is_default,
                label: ([
                    ($f.format_note // ""),
                    (if $f.width then (($f.width | tostring) + "x" + ($f.height | tostring)) else "" end),
                    (if (($f.fps // 0) > 0) then ((($f.fps | floor) | tostring) + " fps") else "" end),
                    ($f.ext // ""),
                    (if (($f.audio_channels // 0) > 0) then ((($f.audio_channels | tostring)) + " ch") else "" end),
                    (if (($f.abr // 0) > 0) then ((($f.abr | round) | tostring) + " kbps")
                     elif (($f.tbr // 0) > 0) then ((($f.tbr | round) | tostring) + " kbps") else "" end),
                    (if $size > 0 then (((($size / 1048576) * 10 | round) / 10 | tostring) + " MiB") else "" end),
                    ($f.language // ""),
                    (if $is_default then "default" else "" end),
                    (if (($f.vcodec // "none") != "none") then ($f.vcodec | tostring) else "" end),
                    (if (($f.acodec // "none") != "none") then ($f.acodec | tostring) else "" end)
                ] | map(select(length > 0)) | join(" · "))
            }
        ]' | head -n 1)
    [[ -z "$result" ]] && result='[]'
    echo "$result"
}

# One yt-dlp job as a JSON object. The PID file is authoritative: pgrep would
# match unrelated processes and break as soon as the command line changes.
json_task_from_yt_dir() {
    local d="$1" pid name="" pct spd="N/A" eta="N/A" dest latest datafile info state="running"
    pid=$(get_ytdlp_pid "$d") || return 1

    # `pause` stops the yt-dlp process with SIGSTOP. It is still alive, so the
    # PID file remains valid, but the snapshot must not keep calling it active.
    local proc_state
    proc_state=$(ps -o stat= -p "$pid" 2>/dev/null)
    proc_state=${proc_state//[[:space:]]/}
    [[ "$proc_state" == T* ]] && state="paused"

    if [[ -f "$d/progress.log" ]]; then
        # yt-dlp uses "Destination:" for direct downloads and "Merging formats
        # into" when it combines separate video/audio streams.
        dest=$(grep -E 'Destination:|Merging formats into' "$d/progress.log" | tail -n 1 \
               | sed -E 's/^.*(Destination:|Merging formats into) //; s/^"//; s/"$//')
        [[ -n "$dest" ]] && name=$(basename "$dest")

        latest=$(grep -E '^\[[^]]+\].*%' "$d/progress.log" | tail -n 1)
        if [[ -n "$latest" ]]; then
            pct=$(printf '%s' "$latest" | sed -nE 's/.* ([0-9]+([.][0-9]+)?)%.*/\1/p' | tail -n 1)
            spd=$(printf '%s' "$latest" | sed -nE 's/.* at +([^ ]+).*/\1/p' | tail -n 1)
            eta=$(printf '%s' "$latest" | sed -nE 's/.* ETA ([^ ]+).*/\1/p' | tail -n 1)
        fi
    fi

    # A partial file already in the job directory is also a valid name when
    # the log has not printed a Destination line yet.
    if [[ -z "$name" ]]; then
        datafile=$(find "$d/data" -maxdepth 1 -type f -printf '%f\n' 2>/dev/null | head -n 1)
        [[ -n "$datafile" ]] && name="$datafile"
    fi

    [[ "$pct" =~ ^[0-9]+([.][0-9]+)?$ ]] || pct=0

    # Derive a readable name from the URL while metadata is still pending.
    # For YouTube links use the video id; for everything else the final path
    # segment (minus query strings) is usually the file name.
    if [[ -z "$name" ]]; then
        local url
        url=$(cat "$d/url.txt" 2>/dev/null | head -n 1)
        if [[ -n "$url" ]]; then
            if [[ "$url" =~ [\?\&]v=([a-zA-Z0-9_-]+) ]]; then
                name="youtube: ${BASH_REMATCH[1]}"
            elif [[ "$url" =~ youtu\.be/([a-zA-Z0-9_-]+) ]]; then
                name="youtube: ${BASH_REMATCH[1]}"
            else
                name=$(printf '%s' "${url%%\?*}" | awk -F/ '{print $NF}')
                [[ -z "$name" ]] && name="$url"
            fi
        fi
    fi

    if [[ "$state" == "paused" ]]; then
        info="Paused"
    elif [[ -n "$name" && "$name" != "Waiting for metadata…" ]]; then
        info="Downloading"
    else
        name="Waiting for metadata…"
        info="Waiting for metadata…"
    fi

    jq -n --arg id "YTDLP-$pid" --arg kind yt --arg name "$name" \
        --arg state "$state" --arg info "$info" --arg error "" --arg speed "${spd:-N/A}" --arg eta "${eta:-N/A}" \
        --arg job "$d" --argjson progress "${pct:-0}" \
        '{id: $id, kind: $kind, name: $name, progress: $progress, speed: $speed, eta: $eta,
          state: $state, info: $info, error: $error, total: 0, completed: 0, job: $job}'
}

json_active() {
    local resp aria item items=()
    resp=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellActive", "params":["token:'"$RPC_SECRET"'"]}' "http://localhost:$RPC_PORT/jsonrpc")
    aria=$(echo "$resp" | jq -c '[.result // [] | .[]? |
        (if ((.totalLength | tonumber) > 0) then (((.completedLength | tonumber) / (.totalLength | tonumber) * 100)) else 0 end) as $progress |
        (if ((.files[0].path // "") != "") or ((.bittorrent.info.name // "") != "") or ((.files[0].uris[0].uri // "") != "") then "Downloading" else "Waiting for metadata…" end) as $info |
        {
            id: .gid,
            kind: "aria2",
            name: (if (.files[0].path // "") != "" then (.files[0].path | split("/") | last)
                   elif (.bittorrent.info.name // "") != "" then .bittorrent.info.name
                   elif (.files[0].uris[0].uri // "") != "" then (.files[0].uris[0].uri | split("?")[0] | split("/") | last)
                   else "Waiting for metadata…" end),
            progress: $progress,
            speed: (((.downloadSpeed | tonumber) / 1024) | floor),
            eta: (if ((.downloadSpeed | tonumber) > 0) then ((((.totalLength | tonumber) - (.completedLength | tonumber)) / (.downloadSpeed | tonumber)) | floor) else 0 end),
            state: (.status // "active"),
            info: $info,
            error: (.errorMessage // ""),
            total: (.totalLength | tonumber),
            completed: (.completedLength | tonumber)
        }
    ] | map(select((.state // "") != "complete" and (.state // "") != "error" and (.state // "") != "removed"))')
    [[ -z "$aria" ]] && aria='[]'

    shopt -s nullglob
    for d in "$YT_TMP_BASE"/job_*; do
        item=$(json_task_from_yt_dir "$d") || continue
        items+=("$item")
    done
    shopt -u nullglob

    if ((${#items[@]} > 0)); then
        jq -n --argjson a "$aria" --argjson y "$(printf '%s\n' "${items[@]}" | jq -s '.')" '$a + $y'
    else
        jq -n --argjson a "$aria" '$a'
    fi
}

json_incomplete() {
    local paused failed line d u canceled=() jobs=() canceled_json='[]' jobs_json='[]'
    paused=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellWaiting", "params":["token:'"$RPC_SECRET"'", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -c '[.result // [] | .[]? | select(.status == "paused") | {id: .gid, kind: "aria2", label: (if (.files[0].path // "") != "" then (.files[0].path | split("/") | last) elif (.files[0].uris[0].uri // "") != "" then (.files[0].uris[0].uri | split("?")[0] | split("/") | last) else "Unknown" end), detail: .gid}]')
    failed=$(curl -s --connect-timeout 1 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStopped", "params":["token:'"$RPC_SECRET"'", 0, 100]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -c '[.result // [] | .[]? | select((.errorCode | tonumber) != 0) | {id: .gid, kind: "error", label: (if (.files[0].path // "") != "" then (.files[0].path | split("/") | last) elif (.files[0].uris[0].uri // "") != "" then (.files[0].uris[0].uri | split("?")[0] | split("/") | last) else "Unknown" end), detail: .gid}]')
    [[ -z "$paused" ]] && paused='[]'
    [[ -z "$failed" ]] && failed='[]'

    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        # Show a short, readable name while keeping the full URL as the action value.
        local short
        short=$(printf '%s' "${line%%\?*}" | awk -F/ '{print $NF}')
        [[ -z "$short" ]] && short="$line"
        [[ ${#short} -gt 60 ]] && short="${short:0:57}…"
        canceled+=("$(jq -n --arg label "$short" --arg detail "$line" '{id: "canceled", kind: "canceled", label: $label, detail: $detail}')")
    done < "$CANCELED_FILE"

    shopt -s nullglob
    for d in "$YT_TMP_BASE"/job_*; do
        [[ -d "$d" ]] || continue
        get_ytdlp_pid "$d" > /dev/null && continue
        u=$(cat "$d/url.txt" 2>/dev/null)
        # Prefer a media name from the log over the opaque job folder name.
        local label=""
        if [[ -f "$d/progress.log" ]]; then
            label=$(grep -E 'Destination:|Merging formats into' "$d/progress.log" | tail -n 1 \
                    | sed -E 's/^.*(Destination:|Merging formats into) //; s/^"//; s/"$//')
            [[ -n "$label" ]] && label=$(basename "$label")
        fi
        if [[ -z "$label" && -n "$u" ]]; then
            if [[ "$u" =~ youtube\.com/watch[\?\&]v=([a-zA-Z0-9_-]+) || "$u" =~ youtu\.be/([a-zA-Z0-9_-]+) ]]; then
                label="youtube: ${BASH_REMATCH[1]}"
            else
                label=$(printf '%s' "${u%%\?*}" | awk -F/ '{print $NF}')
            fi
        fi
        [[ -z "$label" ]] && label=$(basename "$d")
        [[ ${#label} -gt 60 ]] && label="${label:0:57}…"
        jobs+=("$(jq -n --arg label "$label" --arg detail "$u" --arg job "$d" '{id: "ytjob", kind: "ytjob", label: $label, detail: $detail, job: $job}')")
    done
    shopt -u nullglob

    ((${#canceled[@]} > 0)) && canceled_json=$(printf '%s\n' "${canceled[@]}" | jq -s '.')
    ((${#jobs[@]} > 0)) && jobs_json=$(printf '%s\n' "${jobs[@]}" | jq -s '.')

    # Same order as the TUI: failed media jobs, paused, errors, canceled URLs.
    jq -n --argjson j "$jobs_json" --argjson p "$paused" --argjson f "$failed" --argjson c "$canceled_json" '$j + $p + $f + $c'
}

json_lines() {
    local file="$1" line items=()
    [[ -f "$file" ]] || { echo '[]'; return; }
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        items+=("$(jq -n --arg text "$line" '{text: $text}')")
    done < "$file"
    if ((${#items[@]} > 0)); then printf '%s\n' "${items[@]}" | jq -s '.'; else echo '[]'; fi
}

# Completed entries carry the destination path recorded at completion time so
# the GUI can open or reveal the file without guessing.
json_completed() {
    local line path items=()
    [[ -f "$COMPLETED_FILE" ]] || { echo '[]'; return; }
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        path=""
        if [[ -f "$COMPLETED_PATHS_FILE" ]]; then
            path=$(awk -v key="$line" 'index($0, key "\t") == 1 { sub(/^[^\t]*\t/, ""); found = $0 } END { print found }' "$COMPLETED_PATHS_FILE")
        fi
        items+=("$(jq -n --arg text "$line" --arg path "$path" '{text: $text, path: $path}')")
    done < "$COMPLETED_FILE"
    if ((${#items[@]} > 0)); then printf '%s\n' "${items[@]}" | jq -s '.'; else echo '[]'; fi
}

# Exact fixed-string line removal, used by the log screens in the GUI.
delete_log_line() {
    local file="$1" line="$2" tmp="${file}.tmp"
    [[ -f "$file" ]] || return 0
    grep -v -x -F "$line" "$file" > "$tmp" || true
    mv "$tmp" "$file"
}

# Remove the path record that belongs to an exact completed log line.
delete_completed_path() {
    local line="$1" tmp="${COMPLETED_PATHS_FILE}.tmp"
    [[ -f "$COMPLETED_PATHS_FILE" ]] || return 0
    awk -v key="$line" 'index($0, key "\t") != 1' "$COMPLETED_PATHS_FILE" > "$tmp"
    mv "$tmp" "$COMPLETED_PATHS_FILE"
}

# aria2 canonicalizes limits to bytes. Store that same form so the GUI can show
# a consistent value whether or not the daemon is currently running.
normalize_limit() {
    awk -v value="$1" 'BEGIN {
        number = value
        multiplier = 1
        if (value ~ /[Mm]$/) { sub(/[Mm]$/, "", number); multiplier = 1048576 }
        else if (value ~ /[Kk]$/) { sub(/[Kk]$/, "", number); multiplier = 1024 }
        printf "%.0f\n", number * multiplier
    }'
}

read_saved_limit() {
    local value
    value=$(cat "$SPEED_LIMIT_FILE" 2>/dev/null)
    [[ -n "$value" ]] && echo "$value" || echo "0"
}

apply_limit_to_daemon() {
    local value="$1" payload
    # "0" is aria2's way of removing the limit, so it must be sent too.
    [[ -n "$value" ]] || return 0
    payload=$(jq -n --arg token "token:$RPC_SECRET" --arg sp "$value" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.changeGlobalOption", "params":[$token, {"max-overall-download-limit": $sp}]}')
    curl -s --connect-timeout 1 --max-time 2 -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
}

# Validate, normalize, persist, and apply when the daemon is already running.
set_speed_limit() {
    local input="$1" value
    [[ "$input" =~ ^[0-9]+([.][0-9]+)?[KMkm]?$ ]] || return 1
    value=$(normalize_limit "$input")
    printf '%s\n' "$value" > "$SPEED_LIMIT_FILE"
    if is_daemon_running; then
        apply_limit_to_daemon "$value"
    fi
}

get_speed_limit() {
    local value
    if is_daemon_running; then
        value=$(curl -s --connect-timeout 1 --max-time 2 -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.getGlobalOption", "params":["token:'"$RPC_SECRET"'"]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result."max-overall-download-limit" // empty')
        [[ -n "$value" ]] && { echo "$value"; return; }
    fi
    read_saved_limit
}

control_task() {
    local action="$1" id="$2" payload info t_url t_name dir_path
    if [[ "$id" == YTDLP-* ]]; then
        local pid=${id#YTDLP-}
        case "$action" in
            pause)  kill -STOP "$pid" 2>/dev/null || json_fail "Cannot pause process $pid" ;;
            resume) kill -CONT "$pid" 2>/dev/null || json_fail "Cannot resume process $pid" ;;
            cancel)
                # A SIGSTOP'd process keeps SIGTERM pending until it is
                # continued, so wake it before asking it to stop.
                kill -CONT "$pid" 2>/dev/null || true
                kill -TERM "$pid" 2>/dev/null || json_fail "Cannot stop process $pid"
                ;;
            *) json_fail "Unknown action: $action" ;;
        esac
        return 0
    fi

    local method
    case "$action" in
        pause)  method="aria2.forcePause" ;;
        resume) method="aria2.unpause" ;;
        cancel) method="aria2.forceRemove" ;;
        *) json_fail "Unknown action: $action" ;;
    esac

    if [[ "$action" == "cancel" ]]; then
        info=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStatus", "params":["token:'"$RPC_SECRET"'","'"$id"'"]}' "http://localhost:$RPC_PORT/jsonrpc")
        t_url=$(echo "$info" | jq -r '.result?.files?[0]?.uris?[0]?.uri // empty')
        if [[ -z "$t_url" ]]; then
            t_name=$(echo "$info" | jq -r 'if .result?.bittorrent?.info?.name then .result.bittorrent.info.name elif (.result?.files?[0]?.path // "") != "" then (.result.files[0].path | split("/") | last) else empty end')
            [[ -n "$t_name" ]] && t_url=$(grep -iF "$t_name" "$HISTORY_FILE" | tail -n 1 | sed 's/^.* | //')
        fi
    fi

    payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$id" --arg method "$method" '{"jsonrpc":"2.0", "id":"qdl", "method": $method, "params": [$token, $gid]}')
    curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null

    if [[ "$action" == "cancel" ]]; then
        sleep 0.2
        dir_path=$(echo "$info" | jq -r '.result.dir // empty')
        [[ -n "$dir_path" && "$dir_path" == "$TEMP_DIR"/* ]] && rm -rf "$dir_path"
        [[ -n "$t_url" ]] && echo "$t_url" >> "$CANCELED_FILE"
    fi
}

retry_item() {
    local kind="$1" value="$2" payload rand_hash target_dir
    case "$kind" in
        ytjob)
            [[ -d "$value" ]] || json_fail "Job folder not found: $value"
            run_ytdlp_download "$value" & disown "$!"
            ;;
        canceled)
            if ! is_daemon_running; then start_daemon; fi
            rand_hash=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 8)
            target_dir="$TEMP_DIR/$rand_hash"
            if [[ -f "$value" && "$value" == *.torrent ]]; then
                local b64=$(base64 -w 0 < "$value")
                payload=$(jq -n --arg token "token:$RPC_SECRET" --arg b64 "$b64" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addTorrent", "params":[$token, $b64, [], {"dir": $dir}]}')
            else
                payload=$(jq -n --arg token "token:$RPC_SECRET" --arg url "$value" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addUri", "params":[$token, [$url], {"dir": $dir}]}')
            fi
            curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
            grep -v -F "$value" "$CANCELED_FILE" > "${CANCELED_FILE}.tmp"; mv "${CANCELED_FILE}.tmp" "$CANCELED_FILE"
            ;;
        aria2|error)
            payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$value" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.unpause", "params":[$token, $gid]}')
            curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
            ;;
        *) json_fail "Cannot retry: $kind" ;;
    esac
}

clear_item() {
    local kind="$1" value="$2" payload dir_path base d
    case "$kind" in
        ytjob)
            [[ -d "$value" ]] && rm -rf "$value"
            ;;
        canceled)
            grep -v -F "$value" "$CANCELED_FILE" > "${CANCELED_FILE}.tmp"; mv "${CANCELED_FILE}.tmp" "$CANCELED_FILE"
            base=$(basename "$value")
            if [[ -n "$base" && "$base" != "." && "$base" != "/" ]]; then
                for d in "$TEMP_DIR"/*/; do
                    [[ -d "$d" ]] && find "$d" -name "$base*" -print -quit | grep -q . && rm -rf "$d"
                done
            fi
            ;;
        aria2|error)
            dir_path=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStatus", "params":["token:'"$RPC_SECRET"'","'"$value"'"]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result.dir // empty')
            payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$value" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.removeDownloadResult", "params":[$token, $gid]}')
            curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
            [[ -n "$dir_path" && "$dir_path" == "$TEMP_DIR"/* ]] && rm -rf "$dir_path"
            ;;
        *) json_fail "Cannot clear: $kind" ;;
    esac
}

# ==========================================
# CLI PROCESSING
# ==========================================
show_help() {
    echo "Quick Downloader Manager v$VERSION"
    echo "Usage: $(basename "$0") [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  -h, --help           Show this help message."
    echo "  -v, --version        Show version information."
    echo "  -a, --add <url>      Add a standard URL, torrent file, or txt list of URLs."
    echo "  -y, --yt <url>       Download a media URL using yt-dlp (uses default best settings)."
    echo "  --tui                Launch the interactive Terminal User Interface (Default behavior)."
    echo "  --check-deps         Verify runtime dependencies and exit."
    echo "  --install-deps [--yes] Install missing runtime dependencies."
    echo "  --update-ytdlp       Install or update yt-dlp from GitHub Releases."
    echo "  --json <cmd> [args]  Headless JSON API for apps/agents (see README)."
    echo ""
    echo "Note: Running the script without arguments launches the TUI."
}

if [[ $# -gt 0 ]]; then
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --get-active) show_active_tasks; exit 0 ;;
            --get-incomplete) show_incomplete_tasks; exit 0 ;;
            -h|--help) show_help; exit 0 ;;
            -v|--version) echo "Quick Downloader Manager v$VERSION"; exit 0 ;;
            -a|--add)
                if [[ -n "$2" ]]; then add_standard_download "$2"; check_daemon_shutdown; exit 0; else echo "Error: --add requires a URL"; exit 1; fi ;;
            -y|--yt)
                if [[ -n "$2" ]]; then add_ytdlp_cli_default "$2"; exit 0; else echo "Error: --yt requires a URL"; exit 1; fi ;;
            --check-deps)
                print_dependency_status
                exit $? ;;
            --install-deps)
                auto_yes="false"
                [[ "${2:-}" == "--yes" || "${2:-}" == "-y" ]] && auto_yes="true"
                install_missing_deps "$auto_yes"
                exit $? ;;
            --update-ytdlp)
                install_latest_ytdlp_binary
                exit $? ;;
            --tui) break ;;
            --json)
                shift
                sub="${1:-}"
                case "$sub" in
                    active) json_ok "$(json_active)" ;;
                    queue|incomplete) json_ok "$(json_incomplete)" ;;
                    history) json_ok "$(json_lines "$HISTORY_FILE")" ;;
                    completed) json_ok "$(json_completed)" ;;
                    deps) json_deps_status ;;
                    snapshot)
                        json_ok "$(jq -n \
                            --argjson active "$(json_active)" \
                            --argjson queue "$(json_incomplete)" \
                            --arg limit "$(get_speed_limit)" \
                            --argjson history "$(json_lines "$HISTORY_FILE")" \
                            --argjson completed "$(json_completed)" \
                            '{active: $active, queue: $queue, limit: $limit, history: $history, completed: $completed}')" ;;
                    history_clear)
                        [[ -n "$2" ]] || json_fail "--json history_clear needs a line"
                        delete_log_line "$HISTORY_FILE" "$2"
                        json_done ;;
                    completed_clear)
                        [[ -n "$2" ]] || json_fail "--json completed_clear needs a line"
                        delete_log_line "$COMPLETED_FILE" "$2"
                        delete_completed_path "$2"
                        json_done ;;
                    add)
                        [[ -n "$2" ]] || json_fail "--json add needs a URL"
                        input="${2#\'}"; input="${input%\'}"; input="${input#\"}"; input="${input%\"}"
                        # Reject obvious non-URLs before starting aria2 for
                        # nothing, then report a list that contained no URLs.
                        if [[ ! "$input" =~ ^(https?|ftp|magnet): && ! -f "$input" ]]; then
                            json_fail "No valid URLs or .torrent files found"
                        fi
                        add_standard_download "$2" > /dev/null 2>&1
                        status=$?
                        check_daemon_shutdown
                        [[ $status -eq 0 ]] || json_fail "No valid URLs or .torrent files found"
                        json_done ;;
                    media)
                        [[ -n "$2" ]] || json_fail "--json media needs a URL"
                        add_ytdlp_cli_default "$2" > /dev/null 2>&1
                        json_done ;;
                    formats)
                        [[ -n "$2" ]] || json_fail "--json formats needs a URL"
                        json_ok "$(json_formats "$2" "$3")" ;;
                    media_options)
                        [[ -n "$2" ]] || json_fail "--json media_options needs a URL"
                        add_ytdlp_configured "$2" "${3:-false}" "${4:-}" "${5:-}" "${6:-false}" "${7:-false}" "${8:-false}" "${9:-}"
                        json_done ;;
                    pause|resume|cancel)
                        [[ -n "$2" ]] || json_fail "--json $sub needs a task id"
                        control_task "$sub" "$2"
                        json_done ;;
                    retry)
                        [[ -n "$3" ]] || json_fail "--json retry needs a kind and a value"
                        retry_item "$2" "$3"
                        json_done ;;
                    clear)
                        [[ -n "$3" ]] || json_fail "--json clear needs a kind and a value"
                        clear_item "$2" "$3"
                        json_done ;;
                    limit) json_ok "$(jq -n --arg limit "$(get_speed_limit)" '{limit: $limit}')" ;;
                    setlimit)
                        [[ -n "$2" ]] || json_fail "Invalid speed limit"
                        set_speed_limit "$2" || json_fail "Invalid speed limit"
                        json_done ;;
                    setoptions)
                        if is_daemon_running; then
                            local payload
                            payload=$(jq -n --arg token "token:$RPC_SECRET" --arg mc "$MAX_CONCURRENT" --arg px "$PROXY_URL" \
                                '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.changeGlobalOption", "params":[$token, {"max-concurrent-downloads": $mc, "all-proxy": $px}]}')
                            curl -s --connect-timeout 1 --max-time 2 -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null || true
                        fi
                        json_done ;;
                    *) json_fail "Unknown JSON command: $sub" ;;
                esac
                exit 0 ;;
            *) echo "Unknown option: $1"; show_help; exit 1 ;;
        esac
        shift
    done
fi

# ==========================================
# TERMINAL USER INTERFACE (TUI)
# ==========================================
check_dependencies
generate_hook_script
if grep -qE "^(http|ftp|magnet)" "$SESSION_FILE" 2>/dev/null; then
    if ! is_daemon_running; then start_daemon; fi
fi

trap 'check_daemon_shutdown; cleanup_screen' EXIT
trap 'exit 130' SIGINT
trap 'exit 143' SIGTERM
tput smcup
clear

start_tui() {
    while true; do
        local MENU="1. Add Standard URL/Torrent\n2. Add Youtube Media\n3. Active Progress\n4. Recent History\n5. Completed Downloads\n6. Manage Incomplete Queue\n7. Set Speed Limit (Only for Aria2)\n8. Exit"
        local CHOICE=$(echo -e "$MENU" | fzf --reverse --prompt="Main Menu ❯ ")

        case "$CHOICE" in
            *1.*)
                clear
                echo -e "╭──────────────────────────────────────╮"
                echo -e "│       ADD STANDARD DOWNLOAD(S)       │"
                echo -e "╰──────────────────────────────────────╯"
                read -e -p "❯ " RAW_INPUT
                [[ -n "$RAW_INPUT" ]] && add_standard_download "$RAW_INPUT"
                clear
                ;;

            *2.*)
                clear
                echo -e "╭──────────────────────────────────────╮"
                echo -e "│           ADD YOUTUBE MEDIA          │"
                echo -e "╰──────────────────────────────────────╯"
                echo -n "🔗 Enter YouTube/Media link: "
                read -r url
                [[ -z "$url" ]] && continue

                echo -n "📂 Is this a (v)ideo or (p)laylist? [v/p, default: v]: "
                read -r type
                if [[ "$type" == "p" || "$type" == "P" ]]; then
                    local playlist_args="--yes-playlist"; local format_fetch_args="--yes-playlist --playlist-items 1"
                else
                    local playlist_args="--no-playlist"; local format_fetch_args="--no-playlist"
                fi

                echo "⏳ Fetching available formats..."
                local RAW_OUTPUT=$(yt-dlp -4 -F $format_fetch_args "$url" 2>/dev/null)
                if [[ -z "$RAW_OUTPUT" ]]; then echo "❌ Failed to fetch formats."; sleep 1.5; continue; fi

                local HEADER=$(echo "$RAW_OUTPUT" | grep -E "^ID\s+EXT")
                local FORMATS=$(echo "$RAW_OUTPUT" | awk '/^---/{flag=1; next} flag')
                local FORMATS_VIDEO=$(echo "$FORMATS" | grep -vi "audio only" | grep -vi "storyboard")
                local FORMATS_AUDIO=$(echo "$FORMATS" | grep -i "audio only")

                local VIDEO_ID=$(echo "$FORMATS_VIDEO" | fzf --header="$HEADER" --prompt="Select VIDEO (Enter to confirm, ESC to skip) > " --reverse | awk '{print $1}')
                local AUDIO_ID=$(echo "$FORMATS_AUDIO" | fzf --header="$HEADER" --prompt="Select AUDIO (Enter to confirm, ESC to skip) > " --reverse | awk '{print $1}')

                echo -n "📝 Download subtitles? [y/N]: "; read -r get_subs
                echo -n "🔖 Embed chapters? [y/N]: "; read -r get_chapters
                echo -n "📄 Download video description? [y/N]: "; read -r get_desc
                echo -n "📁 Save location? [Press Enter for ~/Downloads]: "; read -r save_path

                [[ -z "$save_path" ]] && save_path="$DL_DIR"
                save_path="${save_path/#\~/$HOME}"
                mkdir -p "$save_path"

                local job_id=$(new_job_id)
                local tmp_dir="$YT_TMP_BASE/$job_id"
                mkdir -p "$tmp_dir/data"

                local cmd=(yt-dlp -4 --newline --no-colors $playlist_args -P "$tmp_dir/data")
                if [[ -n "$VIDEO_ID" && -n "$AUDIO_ID" ]]; then cmd+=(-f "${VIDEO_ID}+${AUDIO_ID}"); elif [[ -n "$VIDEO_ID" ]]; then cmd+=(-f "${VIDEO_ID}"); elif [[ -n "$AUDIO_ID" ]]; then cmd+=(-f "${AUDIO_ID}"); fi
                [[ "$get_subs" =~ ^[Yy]$ ]] && cmd+=(--write-subs --embed-subs --sub-langs "all,en")
                [[ "$get_chapters" =~ ^[Yy]$ ]] && cmd+=(--embed-chapters)
                [[ "$get_desc" =~ ^[Yy]$ ]] && cmd+=(--write-description)
                cmd+=("$url")

                echo "$url" > "$tmp_dir/url.txt"; echo "$save_path" > "$tmp_dir/save_path.txt"
                write_cmd_script "$tmp_dir" "${cmd[@]}"

                echo "$(date '+%Y-%m-%d %H:%M:%S') | $url" >> "$HISTORY_FILE"
                run_ytdlp_download "$tmp_dir" & disown "$!"
                echo "✅ Media Download started in background."; sleep 1; clear
                ;;

            *3.*)
                if ! is_daemon_running; then start_daemon; fi
                while true; do
                    local OUTPUT=$(bash "$0" --get-active | fzf --prompt="Active ❯ " \
                        --header="Tab: Multi-select | P: Pause | U: Unpause (yt-dlp) | C: Cancel | R: Refresh | Q/Esc: Menu" \
                        --bind="r:reload(bash \"$0\" --get-active),R:reload(bash \"$0\" --get-active)" \
                        --expect=esc,q,p,u,c,P,U,C -m)

                    local KEY=$(echo "$OUTPUT" | head -n 1 | tr '[:upper:]' '[:lower:]')
                    local SELECTIONS=$(echo "$OUTPUT" | tail -n +2)

                    if [[ "$KEY" == "esc" || "$KEY" == "q" ]]; then break; fi

                    if [[ -n "$SELECTIONS" && -n "$KEY" ]]; then
                        while IFS= read -r line; do
                            line="${line%$'\r'}"; [[ -z "$line" || "$line" == "No active downloads..." ]] && continue
                            local GID=$(echo "$line" | awk '{print $1}')

                            if [[ "$GID" == YTDLP-* ]]; then
                                local pid=${GID#YTDLP-}
                                if [[ "$KEY" == "p" ]]; then kill -STOP "$pid" 2>/dev/null; fi
                                if [[ "$KEY" == "u" ]]; then kill -CONT "$pid" 2>/dev/null; fi
                                if [[ "$KEY" == "c" ]]; then kill -TERM "$pid" 2>/dev/null; fi
                                continue
                            fi

                            if [[ "$KEY" == "p" ]]; then
                                local payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$GID" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.forcePause", "params":[$token, $gid]}')
                                curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
                            elif [[ "$KEY" == "c" ]]; then
                                local info=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStatus", "params":["token:'"$RPC_SECRET"'", "'"$GID"'"]}' "http://localhost:$RPC_PORT/jsonrpc")
                                if [[ -n "$info" ]]; then
                                    local t_url=$(echo "$info" | jq -r '.result?.files?[0]?.uris?[0]?.uri // empty')
                                    if [[ -z "$t_url" ]]; then
                                        local t_name=$(echo "$info" | jq -r 'if .result?.bittorrent?.info?.name then .result.bittorrent.info.name elif (.result?.files?[0]?.path // "") != "" then (.result.files[0].path | split("/") | last) else empty end')
                                        [[ -n "$t_name" ]] && t_url=$(grep -iF "$t_name" "$HISTORY_FILE" | tail -n 1 | sed 's/^.* | //')
                                    fi
                                fi
                                local payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$GID" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.forceRemove", "params":[$token, $gid]}')
                                curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
                                sleep 0.2
                                local dl_dir_path=$(echo "$info" | jq -r '.result.dir // empty')
                                if [[ -n "$dl_dir_path" && "$dl_dir_path" == "$TEMP_DIR"/* ]]; then rm -rf "$dl_dir_path"; fi
                                if [ -n "$t_url" ]; then echo "$t_url" >> "$CANCELED_FILE"; fi
                            fi
                        done <<< "$SELECTIONS"
                    fi
                done
                ;;

            *4.*)
                while true; do
                    local OUTPUT=$(cat "$HISTORY_FILE" | fzf --prompt="History ❯ " --header="Tab: Multi-select | C: Clear selected | Q/Esc: Menu" --expect=esc,q,c,C -m)
                    local KEY=$(echo "$OUTPUT" | head -n 1 | tr '[:upper:]' '[:lower:]'); local SELECTIONS=$(echo "$OUTPUT" | tail -n +2)
                    if [[ "$KEY" == "esc" || "$KEY" == "q" ]]; then break; fi
                    if [[ "$KEY" == "c" && -n "$SELECTIONS" ]]; then
                        while IFS= read -r line; do
                            line="${line%$'\r'}"; [[ -z "$line" ]] && continue
                            grep -v -F "$line" "$HISTORY_FILE" > "${HISTORY_FILE}.tmp"; mv "${HISTORY_FILE}.tmp" "$HISTORY_FILE"
                        done <<< "$SELECTIONS"
                    fi
                done
                ;;

            *5.*)
                while true; do
                    local OUTPUT=$(cat "$COMPLETED_FILE" | fzf --prompt="Completed ❯ " --header="Tab: Multi-select | C: Clear selected | Q/Esc: Menu" --expect=esc,q,c,C -m)
                    local KEY=$(echo "$OUTPUT" | head -n 1 | tr '[:upper:]' '[:lower:]'); local SELECTIONS=$(echo "$OUTPUT" | tail -n +2)
                    if [[ "$KEY" == "esc" || "$KEY" == "q" ]]; then break; fi
                    if [[ "$KEY" == "c" && -n "$SELECTIONS" ]]; then
                        while IFS= read -r line; do
                            line="${line%$'\r'}"; [[ -z "$line" ]] && continue
                            grep -v -F "$line" "$COMPLETED_FILE" > "${COMPLETED_FILE}.tmp"; mv "${COMPLETED_FILE}.tmp" "$COMPLETED_FILE"
                        done <<< "$SELECTIONS"
                    fi
                done
                ;;

            *6.*)
                if ! is_daemon_running; then start_daemon; fi
                while true; do
                    local OUTPUT=$(bash "$0" --get-incomplete | fzf --prompt="Incomplete Queue ❯ " \
                        --header="Tab: Multi-select | R: Retry/Resume | C: Clear | Q/Esc: Menu" \
                        --expect=esc,q,r,c,R,C -m)

                    local KEY=$(echo "$OUTPUT" | head -n 1 | tr '[:upper:]' '[:lower:]')
                    local SELECTIONS=$(echo "$OUTPUT" | tail -n +2)

                    if [[ "$KEY" == "esc" || "$KEY" == "q" ]]; then break; fi

                    if [[ -n "$SELECTIONS" && -n "$KEY" ]]; then
                        while IFS= read -r line; do
                            line="${line%$'\r'}"; [[ -z "$line" ]] && continue

                            if [[ "$line" == \[YTDLP-FAIL\]* ]]; then
                                local temp="${line#*] }"; local JID="${temp%% | *}"
                                if [[ "$KEY" == "r" ]]; then run_ytdlp_download "$YT_TMP_BASE/$JID" & disown "$!"; fi
                                if [[ "$KEY" == "c" ]]; then rm -rf "$YT_TMP_BASE/$JID"; fi
                                continue
                            fi

                            if [[ "$line" == \[PAUSED\]* || "$line" == \[ERROR\]* ]]; then
                                local temp="${line#*] }"; local GID="${temp%% | *}"
                                if [[ "$KEY" == "r" ]]; then
                                    local payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$GID" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.unpause", "params":[$token, $gid]}')
                                    curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
                                elif [[ "$KEY" == "c" ]]; then
                                    local dl_dir_path=$(curl -s -d '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.tellStatus", "params":["token:'"$RPC_SECRET"'", "'"$GID"'"]}' "http://localhost:$RPC_PORT/jsonrpc" | jq -r '.result.dir // empty')
                                    local payload=$(jq -n --arg token "token:$RPC_SECRET" --arg gid "$GID" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.removeDownloadResult", "params":[$token, $gid]}')
                                    curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null
                                    if [[ -n "$dl_dir_path" && "$dl_dir_path" == "$TEMP_DIR"/* ]]; then rm -rf "$dl_dir_path"; fi
                                fi

                            elif [[ "$line" == \[CANCELED\]* ]]; then
                                local URL="${line#*] }"
                                if [[ "$KEY" == "r" ]]; then
                                    local rand_hash=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 8)
                                    local target_dir="$TEMP_DIR/$rand_hash"
                                    local payload

                                    if [[ -f "$URL" && "$URL" == *.torrent ]]; then
                                        local b64=$(base64 -w 0 < "$URL")
                                        payload=$(jq -n --arg token "token:$RPC_SECRET" --arg b64 "$b64" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addTorrent", "params":[$token, $b64, [], {"dir": $dir}]}')
                                    else
                                        payload=$(jq -n --arg token "token:$RPC_SECRET" --arg url "$URL" --arg dir "$target_dir" '{"jsonrpc":"2.0", "id":"qdl", "method":"aria2.addUri", "params":[$token, [$url], {"dir": $dir}]}')
                                    fi
                                    curl -s -d "$payload" "http://localhost:$RPC_PORT/jsonrpc" > /dev/null

                                    grep -v -F "$URL" "$CANCELED_FILE" > "${CANCELED_FILE}.tmp"; mv "${CANCELED_FILE}.tmp" "$CANCELED_FILE"
                                elif [[ "$KEY" == "c" ]]; then
                                    grep -v -F "$URL" "$CANCELED_FILE" > "${CANCELED_FILE}.tmp"; mv "${CANCELED_FILE}.tmp" "$CANCELED_FILE"
                                    local URL_BASE=$(basename "$URL")
                                    if [[ -n "$URL_BASE" && "$URL_BASE" != "." && "$URL_BASE" != "/" ]]; then
                                        for d in "$TEMP_DIR"/*/; do if [[ -d "$d" ]] && find "$d" -name "$URL_BASE*" -print -quit | grep -q .; then rm -rf "$d"; fi; done
                                    fi
                                fi
                            fi
                        done <<< "$SELECTIONS"
                    fi
                done
                ;;

            *7.*)
                local CURRENT_LIMIT=$(get_speed_limit)
                [[ "$CURRENT_LIMIT" == "0" ]] && local STATUS="Unlimited" || local STATUS="${CURRENT_LIMIT}"
                local SPEED=$(echo "" | fzf --print-query --prompt="Speed Limit (Current: $STATUS) e.g., 2M, 500K, 0 (Esc to cancel) ❯ " --bind="esc:abort" | head -n 1)
                if [[ -n "$SPEED" ]]; then
                    if set_speed_limit "$SPEED"; then
                        echo "✔ Speed limit saved."
                    else
                        echo "✖ Invalid speed limit."
                    fi
                fi
                ;;

            *8.*|"")
                check_daemon_shutdown
                break
                ;;
        esac
    done
}

start_tui
