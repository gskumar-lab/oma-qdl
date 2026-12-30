# Simple Download Manager Roadmap

Planned features and UI/UX improvements inspired by [TrackDrop](https://github.com/gskumar-lab/track-drop), organized by category and release milestone.

---

## Categories

### 1. Input & Browser Integration
- **Drag-and-drop (`DropArea`)**: Drop `http(s)://`, `ftp://`, `magnet:`, `.torrent`, or `.txt` batch URL files anywhere on the window to populate or queue downloads.
- **Smart inline URL action (`Paste` ↔ `×` Clear)**: Show **Paste** when the URL field is empty and swap it to a compact **`×` Clear** button when text is present (alongside Browse `.torrent`).
- **Browser integration (`simple-download-manager://` + extension)**: Register a desktop URI handler (and optional MV3 browser extension) to send links or media URLs from the browser in one click.

### 2. UI & Visual Polish
- **Button micro-interactions**: Add pointing-hand hover cursors (`HoverHandler`), smooth `ColorAnimation` hover/press transitions, and `0.45` disabled opacity on `QdlPrimaryButton`, `QdlQuietButton`, and `QdlTabButton`.
- **Header status dot badge**: Show an 8px status dot on the **Deps** / **Settings** header button (red when required dependencies are missing, amber for optional, green when an update is available).
- **Inline dependency warning banner**: Display a slim actionable banner when required dependencies are missing with a one-click **Verify / Install missing** button.
- **Download type badges (`SourceBadge`)**: Compact colored pill badges on Active/Waiting/Completed rows (`HTTP`, `Magnet`, `Torrent`, `yt-dlp`) for instant scannability.
- **Truncated status tooltip**: Show a hover `ToolTip` on `statusLabel` whenever status/error text is elided.
- **Overflow scrollbars**: Add `ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }` to Active, Waiting, History, Completed, and Dependencies `ListView`s.
- **Keyboard shortcut polish**: Add `Ctrl+0` / `Ctrl+Num+0` to reset text size to default (`14px`) and `Ctrl+Num++` / `Ctrl+Num+-` for numpad zoom.

### 3. Settings & Download Engine
- **Settings modal (`Ctrl+,`)**: Persisted configuration via `QSettings`, passed to `integrated-downloader.sh`:
  - **Default download folder** (replacing the hardcoded `~/Downloads` default).
  - **Max concurrent downloads** (configurable `aria2c --max-concurrent-downloads`, currently fixed at `3`).
  - **YouTube / media cookies** (`--cookies-from-browser` for `firefox`, `chrome`, `chromium`, `brave`, `edge`).
  - **Proxy URL** (HTTP/SOCKS5 passed to `aria2c --all-proxy` and `yt-dlp --proxy`).

### 4. Desktop & Lifecycle UX
- **Close confirmation & "Finish in background"**: Card-style modal when closing the window while downloads are active, offering **Finish in background** (hide window, keep tasks running, notify on completion), **Pause & quit**, or **Cancel**.
- **Native XDG Desktop Portal picker**: Use `org.freedesktop.portal.Desktop` (`Qt6::DBus`) for native Wayland/Hyprland file and folder selection, including a **Browse** button for the Media options save folder.

### 5. Updates & Maintenance
- **In-app app update checker**: Check GitHub Releases/Tags on startup (throttled to 24h) and manually, with one-click pull/install/restart for source installs.
- **One-click `yt-dlp` update**: Dedicated **Update `yt-dlp`** action inside the Dependencies dialog (`yt-dlp -U` / latest GitHub release fetch).

### 6. Packaging & Distribution
- **AppImage packaging**: Portable Linux `AppImage` build target alongside existing Arch (`PKGBUILD`), Debian/Ubuntu (`.deb`), and Fedora/openSUSE (`.rpm`) packages.

---

## Phased Roadmap

### Phase 1 — `v1.4.0`: Input & Quick UI Polish
- [x] Full-window `DropArea` for URLs, magnet links, `.torrent`, and `.txt` lists
- [x] Smart inline URL action (`Paste` ↔ `×` Clear)
- [x] Button micro-interactions (pointing-hand cursor, color transitions, disabled opacity)
- [x] Header status dot badge on **Deps** button + inline dependency warning banner
- [x] Truncated status `ToolTip` & `ScrollBar.AsNeeded` on all `ListView`s
- [x] `Ctrl+0` / `Ctrl+Num+0` text-size reset & numpad zoom shortcuts
- [x] **Update `yt-dlp`** button in the Dependencies dialog

### Phase 2 — `v1.5.0`: Settings, Badges & Engine Controls
- [x] Settings modal (`Ctrl+,`) backed by `QSettings`
- [x] Configurable default download directory
- [x] Configurable max concurrent downloads (`aria2c`)
- [x] `yt-dlp` browser cookies (`--cookies-from-browser`) & proxy URL (`aria2c` + `yt-dlp`)
- [x] Download type badges (`HTTP`, `Magnet`, `Torrent`, `yt-dlp`) on list rows

### Phase 3 — `v1.6.0`: Desktop Lifecycle & Updates
- [x] Close confirmation sheet (**Finish in background** / **Pause & quit** / **Cancel**)
- [x] Native XDG Desktop Portal file/folder picker + Media save-folder Browse button
- [x] In-app GitHub release update check and one-click update/restart

### Phase 4 — `v1.7.0`: Browser Integration & Portable Packaging
- [x] `simple-download-manager://` URI scheme handler + browser extension
- [x] `AppImage` packaging support
