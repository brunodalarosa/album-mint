# Changelog

All notable changes to **AlbumMint** are documented in this file.

## [Unreleased]

## [1.1.1] — 2026-12-28

### Added
- **User-friendly README, privacy guarantees & Montreal screenshots:** Rewrote `README.md` with approachable, jargon-free intro copy, explicit **Private & Safe by Design** (zero telemetry, 100% on-device) documentation, 60-second install instructions, contributor guide, and synthetic Montreal `--demo` screenshots in `docs/screenshots/`.
- **Demo screen jump flags:** Added `--demo-grid`, `--demo-map`, `--demo-confirm`, and `--demo-photos <dir>` (all gated on `--demo`) so contributors can jump directly to specific screens for UI testing and PR screenshots without touching real Photos libraries.

## [1.1.0] — 2026-12-28

### Added
- **Cross-session state persistence:** Saves and restores Date, Place (pin, radius, label), Time of day, screenshot/media toolbar filters, and grid column density across app launches via privacy-safe `UserDefaults` storage (zero photo/album IDs stored; `--demo` stays isolated).
- **Apple-style Welcome modal:** Shows a concise `Welcome to AlbumMint` tutorial sheet on launch with a `Don’t show this again for this version` checkbox (automatically returning on future app versions, and always reopenable via `Help → Welcome to AlbumMint`).
- **AlbumMint Help & About credits:** Replaced the empty system Help menu action with a compact in-app `AlbumMint Help` guide (`⌘?`) covering filters, map gestures, keyboard shortcuts, and non-destructive album safety, and added `"Designed by Bruno Dala Rosa"` and `"Proudly OpenSource"` to the native `About AlbumMint` panel.

### Changed
- **Refined Apple-style Liquid Glass app icon:** Replaced the procedural v1.0.0 icon with the refined Option 1 Liquid Glass Photo Stack + Porcelain Mint Pin artwork (`Assets/AppIconSource.png`), masked into exact Apple macOS squircle geometry across all icon resolutions (`scripts/make_app_icon.zsh`).
- **Updated defaults:** Default Place radius is now `250 m` (paired with Date defaulting to `Last 30d`).

## [1.0.0] — 2026-12-28

### Added
- **Standalone macOS 26+ Liquid Glass app (`AlbumMint`):** Built with native SwiftUI Liquid Glass (`NavigationSplitView`, `.glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass)` / `.glassProminent`) and a reproducible Concept A app icon (`scripts/make_app_icon.zsh`).
- **Three toggleable filter conditions with zero-filter guard:**
  - **Date:** Inclusive full calendar day range (`From` → `Through`) with `This year`, `Last 30d`, and `Last year` presets.
  - **Place (MapKit):** Address/POI search (`MKLocalSearchCompleter` + `MKLocalSearch`), compact sidebar mini-map plus 1-click full-bleed **Expand Map**, viewport-culled live photo clusters, missing-GPS indicator, stationary 1:1 pin drag with live GPU `CAShapeLayer` radius circle (`50 m` – `50 km`), double-click on map or cluster to place pin (without triggering MapKit double-click zoom), press-and-hold to place pin and smoothly grow radius with a live radius pill, and 0.5 s debounced re-filtering.
  - **Time of day:** Inclusive clock-minute range in local Mac time with automatic overnight wrap (`From > Through`).
- **Always-on live dry run & quick preview:** Vertical-first masonry photo grid (`2…6` columns), native `.navigationSubtitle` live match/exclusion count, `Hide screenshots` and `All / Photos / Videos` toolbar controls, click-to-exclude/restore, arrow-key navigation, and Spacebar quick preview (`AVKit` video playback).
- **Non-destructive album creation & appending:** Floating glass action bar with `Confirm new album` (including exact-name collision warning) and `Add to existing` (with live duplicate preview and automatic duplicate skipping), isolated in `PhotoKitAlbumWriter.swift` and verified by `scripts/audit.zsh` to contain zero deletion or destructive PhotoKit APIs.
- **Localization & offline demo:** Bundled translations for `en`, `pt-BR`, `fr`, and `es` (including `InfoPlist.strings`), offline `--demo` synthetic library mode, 100k-item benchmark (`scripts/benchmark.zsh`), and 41 unit tests (`swift test`).
