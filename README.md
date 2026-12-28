# AlbumMint

AlbumMint is a standalone macOS 26+ Swift/SwiftUI app built with Apple's Liquid Glass visual language. It lets you filter your Apple/iCloud Photos library using three toggleable conditions—**Date**, **Place (MapKit)**, and **Time of day**—preview matches in an always-on live dry run, exclude outliers, and non-destructively create or append to Apple Photos albums.

## Features

- **Automatic language selection** — AlbumMint follows macOS preferred languages and per-app overrides. It supports English, Brazilian Portuguese, French, and Spanish. English is the fallback when none match. Album names you enter stay exactly as written, apart from trimming surrounding whitespace.
- **Three Toggleable Filter Conditions** (no library scan until at least one condition is active; filter configuration persists across launches):
  - **Date:** Inclusive calendar day range (`From` → `Through`, defaulting to `Last 30d`) with quick presets (`This year`, `Last 30d`, `Last year`).
  - **Place (MapKit):** Address/POI search (`MKLocalSearch` & autocomplete), draggable pin with translucent mint radius circle (`50 m` – `50 km`, defaulting to `250 m`), double-click anywhere on the map or on a photo cluster to move the pin (without triggering MapKit zoom), press-and-hold to place the pin and smoothly grow the radius, 0.5 s debounced filtering on pin/radius edits, viewport-culled live photo clusters, sidebar mini-map and full-bleed expanded map, and missing-GPS count.
  - **Time of Day:** Inclusive clock-minute range in local Mac time, with automatic overnight wrap (`21:00 → 03:00`).
- **Always-On Live Dry Run & Quick Preview:**
  - Vertical-first masonry photo grid (`2…6` column density slider).
  - Larger libraries filter in the background. While a new result is pending, you can keep browsing the previous grid. Album actions wait for the current selection.
  - Click any item to exclude or restore it, filter by `Hide screenshots` and `All / Photos / Videos`, and press `Space` for quick photo/video playback.
- **Non-Destructive Album Creation & Appending:**
  - Create new Apple Photos albums or append to existing writable albums while automatically skipping duplicates.
  - App-sandboxed and verified by `scripts/audit.zsh` to contain zero deletion or destructive PhotoKit APIs.
- **Offline Demo Mode (`--demo`):**
  - Launch with `--demo` to explore the full interface against a deterministic synthetic library without granting Apple Photos access.

## Requirements

- macOS 26.0+ (Apple Silicon `arm64`)
- Xcode / Swift 6.0+ toolchain

## Building & Testing

The build bundles the translations in `Sources/AlbumMintCore/Resources`, including the Photos permission message. To check a language without changing any Mac settings, use a one-launch override. For example, this opens the Brazilian Portuguese demo.

```zsh
./scripts/build.zsh --no-install
open -n "$PWD/dist/AlbumMint.app" --args --demo -AppleLanguages '(pt-BR)' -AppleLocale pt_BR
```

The benchmark uses 100,000 synthetic metadata records and reports the median of seven optimized runs. It measures filtering and clustering separately from fetching Photos data, downloading media, and rendering the grid.

```zsh
./scripts/benchmark.zsh
```

Run unit tests (offline, no Apple Photos permission required):

```zsh
swift test
```

Build, codesign, and install to `~/Applications/AlbumMint.app`:

```zsh
./scripts/build.zsh
```

Launch in offline demo mode:

```zsh
open -n ~/Applications/AlbumMint.app --args --demo
```

Run the non-destructive source, entitlement, and binary audit:

```zsh
./scripts/audit.zsh --self-test
./scripts/audit.zsh --audit-sources .
./scripts/audit.zsh --audit-app ~/Applications/AlbumMint.app
```

## License

MIT License — see [LICENSE](LICENSE).
