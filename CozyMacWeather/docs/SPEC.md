# CozyMacWeather — Engineering Handoff & Technical Specification

Native macOS 14+ (Sonoma/Sequoia) Menu Bar utility rendering real-time, GPU-accelerated weather effects and interactive desktop physics across all connected displays.

Distributed directly via our website as a `.dmg` (not the Mac App Store): no App Sandbox, Hardened Runtime compatible for notarization later. Domain + live Stripe backend come later — build the macOS client with a decoupled licensing layer.

## 1. Tech Stack & Project Rules

- **Build system:** pure SwiftPM (`Package.swift`, `.macOS(.v14)`), no `.xcodeproj`. Must compile/run via `swift build` / `swift run`.
- **Frameworks:** Swift 5.9+, SwiftUI (popover), AppKit (`NSStatusItem`, borderless `NSWindow`), Metal (MetalKit, `MTKView`, `SIMD2<Float>`), CoreGraphics (`CGWindowListCopyWindowInfo`), optional Accessibility (`AXUIElement`) for exact Dock bounds.
- **Dependencies:** zero third-party.
- **Philosophy:** shortest, cleanest, idiomatic Swift. No enterprise patterns. Shaders must load reliably from CLI builds (bundled `.metal` or runtime `makeLibrary(source:)`).

```
CozyMacWeather/
├── Package.swift
└── Sources/
    ├── App/          CozyMacWeatherApp.swift (@main, .accessory, URL scheme), AppDelegate.swift (status item, popover, hotkey, sleep/fullscreen)
    ├── Models/       WeatherMode.swift (8 modes + Pro lock), WeatherSettings.swift (@Observable, UserDefaults)
    ├── Windowing/    OverlayWindowManager.swift (1 overlay per NSScreen), WindowTracker.swift (500 ms CGWindowList cache + Dock)
    ├── Engine/       ParticleSystem.swift (CPU SIMD physics, buffered snapshots), AccumulationBins.swift (1D height maps)
    ├── Toys/         DesktopToysEngine.swift, ToyRenderer.swift
    ├── Renderer/     MetalRenderer.swift (bounded surface, single instanced draw), Shaders.metal (8 procedural modes)
    ├── Licensing/    LicenseManager.swift
    └── UI/           MenuBarView.swift
```

## 2. Core Technical Specifications

### A. Menu Bar Agent & Multi-Monitor Overlays
- `NSApp.setActivationPolicy(.accessory)`; `NSStatusItem` with `cloud.snow.fill` opening a SwiftUI `NSPopover`.
- Global hotkey **⌃⌥⌘L** toggles pause/resume.
- One borderless transparent `NSWindow` per `NSScreen` (`isOpaque = false`, `.clear`, no shadow), rebuilt on `didChangeScreenParametersNotification`.
- `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
- Layers: **Behind Windows** = `CGWindowLevelForKey(.desktopIconWindow) + 1`; **In Front** = `.floating`.
- `ignoresMouseEvents = true` by default; flip to `false` only while hovering an interactive entity (snowball, snowman, tree).

### B. Window & Dock Geometry (no Screen Recording permission)
- Never capture pixels (no ScreenCaptureKit / `CGWindowListCreateImage`).
- Poll `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)` every 500 ms into a shared cache; filter own overlays, wallpaper, menu bar.
- Convert CG top-left coordinates to AppKit/Metal bottom-left per screen.
- Dock: if `AXIsProcessTrusted()`, read exact Dock frame via AX; else a mathematical fallback rect at the bottom of the primary screen.

### C. Metal Renderer & 8 Procedural Shaders
- Cap drawable to ~2.07 MP per display (1920×1080 equivalent).
- CPU `SIMD2<Float>` physics → GPU buffer → one instanced draw call (100–10,000 particles).
- 100 % procedural, no textures:
  - **Snow (Free):** soft AA flakes, depth/size variation, sinusoidal sway.
  - **Rain (Pro):** angled streaks with wet-glass highlights + shadows (legible on light & dark wallpapers).
  - **Blossom (Pro):** pink petals, 3D-like flutter, wind drift.
  - **Leaves (Pro):** autumn leaves tumbling with gusts and cursor turbulence.
  - **Fireflies (Pro):** warm glowing orbs swarming toward the cursor.
  - **Meteors (Pro):** time-hashed shooting stars, additive light in linear space.
  - **Fog (Pro):** soft drifting mist layers reacting to the cursor.
  - **Dandelions (Pro):** light seeds floating organically.

### D. CPU Physics & 1D Accumulation Bins
- 1D horizontal buckets (~4 pt) along every tracked window's top edge and the Dock/screen bottom.
- Snow: hits increment bin height + neighbour smoothing (drifts); slow decay when melting enabled.
- Rain runoff: water flows to window corners and drips down vertical sides.
- Cursor plowing: cursor through a drift sprays particles and clears bins.
- Window shake/fling: slow moves carry snow; fast shakes release it as particles; closed/minimized windows drop snow in clumps.

### E. Interactive Desktop Toys (Pro)
- **Snowballs & Snowman builder:** drag along Dock drift to roll a snowball; drag & fling; stack 3 → decorated snowman (max 3); snowmen draggable onto window tops/Dock; thrown snowball breaks a snowman.
- **Mini snowplow:** drives along the bottom when the Dock drift exceeds a threshold.
- **Falling Christmas tree:** placed on a window top; falls into the bottom drift when the window moves away.
- **Notch cable car:** cable from notch (or top-center) to frontmost window top; cabin travels and lands.

### F. Freemium & Deep Link
- **Free:** Snow + accumulation, cursor plowing, window shake.
- **Pro ($10 one-time):** other 7 modes, curated wallpapers, all 4 toys.
- All locked items visible in `MenuBarView` with lock badge + prominent **"Unlock All Effects — $10"** → Stripe Checkout via `NSWorkspace.shared.open(...)`.
- URL scheme `cozymacweather://activate?key=XXXX` activates Pro in `LicenseManager`; manual key field fallback; `#if DEBUG` isPro toggle in `MenuBarView`.

### G. Power & Lifecycle
- 30 FPS default; Max Performance toggle → 60/120 FPS. Low Power Mode → 20 FPS + half particles.
- Auto-pause on display sleep (`screensDidSleepNotification`), screen lock, or full-screen app covering the display.

## 3. Milestones (build, fix warnings, commit after each)
1. **Foundation & Metal core:** Package, menu bar agent, settings, multi-monitor click-through overlays, ParticleSystem, MetalRenderer with Snow + Rain, Behind/Front toggle.
2. **Window geometry & accumulation:** WindowTracker + AccumulationBins (settling, rain runoff, plowing, shake/fling).
3. **All 8 shaders & toys:** remaining 6 shaders + DesktopToysEngine with selective hit-testing.
4. **Freemium, deep link & power:** LicenseManager, lock badges, Low Power throttling, sleep/lock/full-screen pausing.
