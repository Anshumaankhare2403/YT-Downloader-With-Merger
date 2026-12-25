<p align="center">
  <img src="resources/icons/icon.png" alt="YT Downloader Logo" width="110" />
</p>

# YT Downloader — Self-Contained Desktop & Android Application

A fast, self-contained media downloader for **Windows** (built with **Electron**, **React**, **Vite**, **Tailwind CSS**, **Express**, and **Socket.IO**, bundled with **yt-dlp**, **FFmpeg**, and **FFprobe**) and **Android 13+** (built with **Flutter** and native Kotlin `MediaMuxer` / `MediaStore`).

YT Downloader lets you inspect media URLs, preview metadata and available formats, pick your preferred resolution and audio language, and download media in three modes with real-time progress tracking and in-app updates:

1. **Video + Audio (Merged)**: Downloads the selected video stream and compatible audio track (defaulting to the video's **original language**, with manual language selection for multi-audio/dubbed videos) and merges them into MP4 or WebM via FFmpeg.
2. **Video Only**: Downloads the raw video stream without an audio track.
3. **Audio Only**: Exports the original audio stream (`m4a` / `webm`) or converts it to high-bitrate MP3 (`256k`) via FFmpeg.

The packaged application is **100% self-contained**: end users do not need to install Node.js, Python, FFmpeg, or yt-dlp separately.

---

## Key Features Explained

### 1. Media Inspection, CDN Size Probing & Caching
- Paste any supported URL (YouTube, Instagram, Facebook, etc.) into the **Downloader** bar (with one-click **Paste** and **Clear** controls) and click **Inspect Media**.
- Displays an animated **Inspection Loading Screen** while `yt-dlp --dump-single-json` extracts metadata, thumbnails, duration, channel info, and all available streams.
- **Exact File Size Probing (`Instagram` / `Facebook` / CDNs):** For direct HTTP(S) CDN streams where platforms omit `filesize` metadata, `YtDlpService.enrichFormatSizes` runs concurrent HTTP `HEAD` / 1-byte `Range` probes (`probeUrlSize`) without downloading media bytes so quality cards show real MB/KB file sizes instead of `Unknown`.
- **Platform Format Support:** `FormatService` preserves muxed streams with omitted codec metadata (e.g., Facebook `HD` / `SD` streams), applies format duration fallbacks, and `QualitySelector` displays combined `video + audio` size in Merged mode.
- Parsed metadata is cached in memory (`backend/services/metadataCache.js`) so starting a download immediately after inspection skips redundant extraction.

### 2. Multi-Language Audio Track Selection (`Video + Audio`)
- Many YouTube videos include multiple dubbed audio tracks alongside the original audio.
- `FormatService` inspects `language`, `language_preference`, and `format_note` metadata to identify the **original audio language** and exposes sorted `audioLanguages` (original first).
- In **Video + Audio** mode, the **Audio Language** selector displays available tracks, defaults to the video's original language, and automatically pairs the highest-bitrate compatible audio codec (`M4A/AAC` for MP4/H.264, `WebM/Opus` for VP9/AV1, preferring non-DRC tracks).

### 3. Real-Time Download Progress (UI + Backend)
- `YtDlpService` launches `yt-dlp` with parallel fragment connections (`-N 5`) and structured `--progress-template` (`YTDLP_PROGRESS:` / `YTDLP_POSTPROCESS:`) JSON output, sanitizing missing `NA` values and tracking multi-stream progress smoothly across video download, audio download, FFmpeg merge, and stream verification (`0% → 100%`).
- **Frontend**: Streams updates over **Socket.IO** (`download:progress` & `download:snapshot`) with speed, ETA, and monotonic progress bars. Once a download reaches `100%`, the progress bar is hidden and replaced by a clean **Finished** card with **Open File** and **Show in Folder** actions.
- **Backend Console**: `DownloadService.logProgress` logs throttled real-time progress lines (percentage, bytes, speed, ETA, and phase) directly to the backend terminal and Electron supervisor logs.

### 4. Open File & Show in Folder
- Works seamlessly in **both** the packaged Electron desktop app (`window.electronAPI` via `electron/preload.cjs`) and browser dev mode (authenticated Express fallback endpoints `POST /api/downloads/open-file` and `POST /api/downloads/open-folder`).
- On Windows, **Show in Folder** invokes `explorer.exe /select,"<path>"` directly so Explorer opens in the foreground with the downloaded file highlighted. Strictly validates paths against the configured download directory and recorded task/history outputs.

### 5. In-App Auto-Updater & Automated Dual Releases
- On desktop startup (~3.5s after boot) and manually via **Settings → Application Updates → Check for Updates**, `electron/services/updateService.js` queries GitHub Releases (`Anshumaankhare2403/YT-Downloader-With-Merger`).
- When a newer version is found, **UpdateModal** renders formatted release notes (`frontend/src/utils/releaseNotes.js` for Markdown headings, lists, bold emphasis, and inline code), streams the Windows `.exe` installer with live progress to `%TEMP%\yt-downloader-updates`, and offers **Install & Restart** to launch setup cleanly.
- Pushing any `v*` Git tag triggers [.github/workflows/release.yml](.github/workflows/release.yml) on GitHub Actions to run tests, publish Windows NSIS Setup + Portable `.exe` installers, and build & upload the Android release `.apk` (using pinned Flutter `3.47.9`).

### 6. Ink & Canvas Dual Theme & Startup Splash
- Includes a minimum **2.5s startup splash screen** (`AppLoadingScreen`) while initializing local settings, download state, and Socket.IO.
- Supports **Ink Dark** (`#09090B`) and **Canvas Light** (`#F6F4F0`) themes persisted in `localStorage`.

### 7. Flutter Android Mobile App (`android/`)
- Located in `android/` (`yt_downloader_mobile`), built with **Flutter** and styled to match the **Ink & Canvas** monochrome theme (including monochrome bottom `NavigationBar` active indicator & tap highlights, plus legacy and Android 13+ monochrome adaptive launcher icons).
- Targets **Android 13 (API 33) through the latest Android versions** (`minSdk = 33`).
- Runs **standalone on-device by default** for YouTube URLs via direct Innertube extraction (`VISIONOS` primary + `IOS` fallback) and 2 MB chunked `Range` downloads (`android/lib/services/local_engine_service.dart`), hardware `MediaMuxer` video+audio merging, and `MediaStore.Downloads` (`Downloads/YT Downloader/`).
- Supports an optional **Remote PC Server** mode in Settings to connect over LAN to your desktop backend (which also handles Instagram, Facebook, and all `yt-dlp` extractors).

### 8. Browser Web Extension (`extension/`)
- Chrome, Edge, and Brave **Manifest V3** browser companion located in `extension/`.
- **Zero-Config Desktop Auto-Discovery & Auto-Start:** Automatically discovers the running YT Downloader Desktop app (`127.0.0.1:48921/discover`), OR silently launches the background `yt-dlp` + `FFmpeg` engine on demand via Chrome/Edge **Native Messaging** (`com.ytdownloader.host`) + a **Start Engine** button when offline (no terminal needed once registered via `npm run register:extension-host` or opening YT Downloader Desktop).
- **One-Click Media Inspection:** Auto-fills the active tab URL on YouTube, Instagram, or Facebook, adds a right-click **"Download with YT Downloader"** context menu, and provides a toggleable floating **"YT Download"** button on supported video pages.
- **Full Popup Controls & Live Conversion Progress:** Pick Video + Audio / Video Only / Audio Only (or MP3), resolution with exact probed/combined file sizes, audio language, live download/conversion stage progress (`Downloading → Converting → Saving`), toolbar badge count, and completion notifications.
- **Install Unpacked:** Run `npm run register:extension-host` once (or launch YT Downloader Desktop once) so browsers can auto-start the backend, then open `chrome://extensions` (or `edge://extensions`), enable **Developer mode**, click **Load unpacked**, and select `extension/`.

---

## Architecture Diagram

```
+-------------------------------------------------------------------------+
|                              ELECTRON DESKTOP                           |
|                                                                         |
|  +--------------------------------+   +-------------------------------+ |
|  |     REACT + VITE FRONTEND      |   |        ELECTRON MAIN          | |
|  |  (Context Isolation: true)     |   |   - Lifecycle Manager         | |
|  |  - Startup & Inspection Splash |   |   - Native Windows Dialogs    | |
|  |  - Format & Language Selector  |   |   - GitHub In-App Updater     | |
|  |  - Live Progress & History     |   |   - Session Token Generator   | |
|  +----------------+---------------+   +---------------+---------------+ |
|                   |                                   |                 |
|                   | IPC (electron/preload.cjs)        |                 |
|                   +----------------->                 | Spawns &        |
|                                                       | Supervises      |
|                   +-----------------------------------+                 |
|                   |                                                     |
|                   v                                                     |
|  +--------------------------------------------------------------------+ |
|  |                      LOCAL NODE.JS EXPRESS BACKEND                 | |
|  |                   (Bound to 127.0.0.1 on dynamic port)             | |
|  |   - REST API (Metadata, Downloads, Open File/Folder, Settings)     | |
|  |   - Socket.IO Real-time Progress Server + Console Logger           | |
|  |   - Session Token Authentication & Metadata Cache                  | |
|  |   - Process Manager (Zero Orphan Subprocess Guarantee)             | |
|  +--------------------+---------------------------+-------------------+ |
+-----------------------|---------------------------|---------------------+
                        | Spawns with array args    | Spawns with array args
                        v                           v
     +--------------------------------+  +--------------------------------+
     |       BUNDLED yt-dlp.exe       |  |   BUNDLED ffmpeg & ffprobe     |
     |   - JSON metadata extraction   |  |   - Stream merging (-c copy)   |
     |   - Multi-connection (-N 5)    |  |   - Audio transcode (256k MP3) |
     |   - Progress template stream   |  |   - Stream verification        |
     +--------------------------------+  +--------------------------------+
```

---

## Technology Stack

| Layer | Technology | Version | Purpose |
|---|---|---|---|
| **Frontend** | React | `^18.3.1` | User interface and state management |
| **Build Tool** | Vite | `^6.1.0` | Fast asset bundler & HMR dev server |
| **Styling** | Tailwind CSS | `^3.4.17` | Ink & Canvas dual-theme UI |
| **Icons** | Lucide React | `^0.475.0` | Vector interface iconography |
| **Desktop Runtime** | Electron | `^34.2.0` | Windows desktop shell & IPC host |
| **Backend** | Express | `^4.21.2` | Local REST service on `127.0.0.1` |
| **Realtime** | Socket.IO | `^4.8.1` | Live download progress & snapshots |
| **Media Extraction** | yt-dlp | `2026.10.26` | Metadata & stream extraction (`-N 5`) |
| **Media Processing** | FFmpeg & FFprobe | `9.0.2 Gyan` | Stream merging, MP3 encoding, verification |
| **Packaging** | Electron Builder | `^25.1.8` | NSIS Installer & Portable Windows EXE |
| **Testing** | Vitest & Supertest | `^3.0.5` | Unit, integration, E2E, & security tests |

---

## Project Structure

```
YT-Downloader-With-Merger/
├── .github/
│   └── workflows/
│       └── release.yml             # Automated Windows (.exe) & Android (.apk) release workflow
├── electron/
│   ├── main.js                     # Main Electron process & window lifecycle
│   ├── preload.cjs                 # Context-isolated CommonJS IPC bridge
│   ├── ipc/
│   │   ├── appHandlers.js          # Dialogs, shell open, and updater IPC handlers
│   │   └── downloadHandlers.js     # Download IPC coordination
│   └── services/
│       ├── backendLifecycle.js     # Dynamic port supervisor & health checker
│       └── updateService.js        # GitHub Releases check, download, & installer runner
│
├── backend/
│   ├── server.js                   # HTTP & Socket.IO server entry point
│   ├── app.js                      # Express middleware and route registration
│   ├── routes/
│   │   ├── metadataRoutes.js       # URL format inspection routes
│   │   ├── downloadRoutes.js       # Task, history, & open-file/folder routes
│   │   └── settingsRoutes.js       # Storage, temp cache, & preferences routes
│   ├── controllers/
│   │   ├── metadataController.js   # Metadata inspection handler
│   │   └── downloadController.js   # Download, history, & safe OS file/folder opener
│   ├── services/
│   │   ├── ytDlpService.js         # Safe yt-dlp spawn + NA-safe progress parser
│   │   ├── ffmpegService.js        # Stream merging, MP3 conversion, & FFprobe checks
│   │   ├── formatService.js        # Format/language parsing, codec matching, sizing
│   │   ├── metadataCache.js        # In-memory TTL metadata cache
│   │   └── downloadService.js      # Concurrency queue, progress math, & console logs
│   ├── middleware/
│   │   ├── validation.js           # URL validation & session token auth
│   │   └── errorHandler.js         # Error handling with internal path masking
│   └── utils/
│       ├── processManager.js       # Child process registry & tree cancellation
│       ├── fileManager.js          # Binary discovery, path validation, temp cleanup
│       └── sizeFormatter.js        # Byte, speed, duration, & ETA formatters
│
├── frontend/
│   ├── public/                     # Static icons & logos (relative ./ paths)
│   ├── src/
│   │   ├── components/
│   │   │   ├── Navbar.jsx          # Header, tabs, engine status, dynamic version, theme
│   │   │   ├── LoadingScreen.jsx   # Startup splash & media inspection skeletons
│   │   │   ├── UpdateModal.jsx     # In-app update prompt, download bar, & installer CTA
│   │   │   ├── UrlInput.jsx        # URL input, paste/clear, & Inspect Media button
│   │   │   ├── VideoPreview.jsx    # Thumbnail, duration, title, uploader, metrics
│   │   │   ├── DownloadModeSelector.jsx # Video+Audio / Video Only / Audio Only cards
│   │   │   ├── QualitySelector.jsx # Resolution cards, audio language pills, MP3 toggle
│   │   │   ├── FormatTable.jsx     # Full sortable/filterable streams table
│   │   │   ├── DownloadProgress.jsx# Live progress card & Open File / Show in Folder
│   │   │   └── DownloadHistory.jsx # Download history table with Open File / Folder
│   │   ├── pages/
│   │   │   ├── Home.jsx            # Media inspection & download initiation page
│   │   │   ├── Downloads.jsx       # Active/Completed/Failed download manager
│   │   │   └── Settings.jsx        # Folder, concurrency, cache, diagnostics, & updates
│   │   ├── services/
│   │   │   └── api.js              # Axios, Socket.IO, & Electron/REST file actions
│   │   ├── utils/
│   │   │   ├── mediaHelpers.js     # Audio codec matching & combined Video+Audio sizing
│   │   │   └── releaseNotes.js     # Markdown release-note parser for UpdateModal
│   │   ├── App.jsx                 # Root state, Socket.IO sync, & updater orchestration
│   │   ├── main.jsx                # React DOM entry
│   │   └── index.css               # Tailwind & CSS theme variables
│   ├── index.html
│   ├── package.json
│   ├── vite.config.js
│   └── tailwind.config.js
│
├── android/                        # Flutter Android 13+ mobile client
│   ├── android/app/src/main/
│   │   ├── kotlin/.../MainActivity.kt # Hardware MediaMuxer & MediaStore.Downloads bridge
│   │   └── res/                    # Legacy & Android 13+ monochrome adaptive icons
│   ├── lib/
│   │   ├── services/
│   │   │   ├── local_engine_service.dart # Innertube extractor & 2 MB chunked downloader
│   │   │   └── api_service.dart    # Optional LAN PC backend client
│   │   ├── theme/app_theme.dart    # Ink & Canvas monochrome Material 3 themes
│   │   └── main.dart               # App entry, navigation bar, & dual-mode orchestration
│   ├── test/widget_test.dart       # Flutter widget & service unit tests
│   └── pubspec.yaml                # Flutter dependencies & mobile version
│
├── resources/
│   ├── win/                        # Bundled yt-dlp.exe, ffmpeg.exe, ffprobe.exe
│   └── icons/                      # App icons (.ico, .png, .svg)
│
├── tests/
│   ├── unit/                       # Unit tests (formatService, ytDlpService, updateService, etc.)
│   ├── integration/                # Integration & real E2E download lifecycle tests
│   ├── security/                   # Injection, traversal, & auth tests
│   └── fixtures/                   # Sample metadata JSON fixtures
│
├── scripts/
│   ├── download-binaries.js        # Automated Windows binary downloader
│   ├── verify-binaries.js          # Executable verification script
│   ├── create-icon.ps1             # Icon generator script
│   ├── dev.js                      # Development runner (Vite + Electron)
│   └── build.js                    # Full build, test, & packaging orchestrator
│
├── electron-builder.yml            # Electron Builder & GitHub publish configuration
├── package.json                    # Root dependencies & scripts
└── README.md
```

---

## Getting Started (Developers)

### Prerequisites
- Windows 10 or 11 (x64)
- Node.js `^20.0.0` or higher
- Git

### Installation
```powershell
git clone https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger.git
cd YT-Downloader-With-Merger

# Install root dependencies (Electron, backend, test tools)
npm install

# Install frontend dependencies (React, Vite, Tailwind)
npm install --prefix frontend
```

### Download & Verify Binaries
Download official pre-built `yt-dlp.exe`, `ffmpeg.exe`, and `ffprobe.exe` into `resources/win/`:
```powershell
npm run download-binaries
npm run verify-binaries
```

---

## Running in Development

Launch both Vite and the Electron desktop application with hot reload:
```powershell
npm run dev
```

Or run backend and frontend independently:
```powershell
# Start Express backend standalone
npm run start:backend

# Start Vite frontend dev server
npm run dev:frontend
```

---

## Running Automated Tests

```powershell
# Run the full test suite (unit, integration, security, and live E2E)
npm test

# Run fast offline unit, API, and security suites
npx vitest run tests/unit tests/integration/downloadApi.test.js tests/integration/metadataApi.test.js tests/integration/settingsApi.test.js tests/security

# Run tests in watch mode
npm run test:watch
# Run Android static analysis & Flutter tests (in android/)
cd android; flutter analyze; flutter test
```

Test suites:
- **Unit (`tests/unit/`)**: `formatService` (including multi-language audio & Facebook `HD`/`SD` parsing), `ytDlpService` (`NA`-safe progress parsing & CDN `enrichFormatSizes`), `mediaHelpers` (combined download sizing), `releaseNotes` (Markdown parsing), `updateService` (semver, URL allowlist, installer path check), `sizeFormatter`, `validation`, `fileManager`, `processManager`.
- **Integration (`tests/integration/`)**: Metadata API, Download API (including `/open-file` and `/open-folder` auth & path checks), Settings API, FFmpeg merging/FFprobe verification, and live E2E lifecycle.
- **Security (`tests/security/`)**: Command injection rejection, filename/path traversal defense, and session token enforcement.
- **Android (`android/test/`)**: `LocalEngineService` Innertube parsing/fallback tests, `AppTheme` monochrome indicator tests, and `DownloadProgressCard` widget tests.

---

## Packaging & Releasing

Build the production React frontend and package Windows installers into `release/`:

```powershell
# Full verified pipeline (binaries + frontend build + tests + electron-builder)
npm run build

# Build frontend first, then package specific targets
npm run build:frontend
npm run dist:all         # NSIS Installer + Portable EXE
npm run dist:nsis        # NSIS Installer only
npm run dist:portable    # Portable EXE only
npm run pack             # Unpacked directory for quick local testing
```

Generated deliverables:
- **Windows Installer**: `release/YT Downloader Setup <version>.exe`
- **Portable Executable**: `release/YT Downloader-Portable-<version>.exe`
- **Update Metadata**: `release/latest.yml` & `.blockmap`
- **Android APK (`cd android && flutter build apk --release`)**: `android/build/app/outputs/flutter-apk/app-release.apk`

### Publishing a GitHub Release
Tagging and pushing a version (`vX.Y.Z`) automatically triggers `.github/workflows/release.yml` to build and publish both the Windows `.exe` installers and Android `.apk` on GitHub so existing desktop installations detect and download the update in-app:
```powershell
git tag v1.3.11
git push origin main --tags
```

---

## Security Considerations

1. **Context Isolation**: Enabled in Electron's `BrowserWindow` (`nodeIntegration: false`, `contextIsolation: true`).
2. **Minimal Preload API**: Only explicit, validated IPC bridges are exposed on `window.electronAPI` via `electron/preload.cjs`.
3. **Loopback & Session Token Protection**: Express binds strictly to `127.0.0.1` on an ephemeral port and enforces an in-memory per-session token on protected REST and Socket.IO endpoints.
4. **No Shell Injection**: All external tools (`yt-dlp.exe`, `ffmpeg.exe`, `ffprobe.exe`, `explorer.exe`) are invoked via `child_process.spawn` with `shell: false`.
5. **Path & Update URL Validation**: File open/folder actions restrict targets to the configured download folder or recorded task/history paths, and the in-app updater only downloads `.exe` installers over HTTPS from GitHub domains into an isolated temp folder.

---

## Binary Licensing & Attribution

- **yt-dlp**: Licensed under The Unlicense ([yt-dlp repository](https://github.com/yt-dlp/yt-dlp)).
- **FFmpeg & FFprobe**: Licensed under the GNU General Public License (GPL) version 3 ([FFmpeg project](https://ffmpeg.org)). Windows build provided by Gyan.dev.
- **Electron**: Licensed under the MIT License ([Electron](https://github.com/electron/electron)).

---

## Troubleshooting

- **Antivirus Delays**: If security software delays bundled binaries, ensure `resources/win/` is permitted.
- **YouTube JS Challenge Solving**: `yt-dlp` uses the bundled Node.js runtime (`--js-runtimes node`) automatically.
- **Temporary Storage**: Scratch files are stored in `%TEMP%\yt-downloader-temp` and cleaned automatically; manual cleanup is available under **Settings → Clear Temp Cache**.
