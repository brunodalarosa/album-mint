<p align="center">
  <img src="docs/screenshots/app-icon.png" alt="AlbumMint app icon" width="112" height="112" />
</p>

<h1 align="center">AlbumMint</h1>

<p align="center">
  <strong>Turn Date, MapKit Place, and Time-of-day rules into iCloud-syncing Apple Photos albums — with an always-on live dry run and zero deletion code.</strong>
</p>

<p align="center">
  macOS 26+ (Apple Silicon) · Liquid Glass · Native Swift 6 · Audited Non-Destructive · MIT License
</p>

<p align="center">
  <img src="docs/screenshots/dry-run-grid.jpg" alt="AlbumMint live dry-run masonry grid filtering Montreal photos by Date and Place" width="100%" />
</p>

---

## Why AlbumMint?

Apple Photos Smart Albums are great, except they **don't sync to iPhone/iPad** and **can't filter by a map radius or time-of-day window**.

AlbumMint fills that gap natively on macOS 26+ with Apple's **Liquid Glass** design language:

- **Combine 3 toggleable conditions:**
  - **Date:** Inclusive calendar days (`From` → `Through`, defaulting to `Last 30d`) with 1-click presets (`This year`, `Last 30d`, `Last year`).
  - **Place (MapKit):** Search any address or landmark, drag the mint pin smoothly, double-click anywhere on the map or on a photo cluster to move the pin without zooming, or press and hold to slowly grow the radius (`50 m` – `50 km`, default `250 m`).
  - **Time of day:** Inclusive clock minutes in local Mac time with automatic overnight wrap (e.g., `9:00 PM → 3:00 AM`).
- **Always-on live dry run:** Browse matches in a vertical-first masonry grid (`2…6` columns), hide screenshots or slice Photos/Videos, click outliers to exclude them, and press `Space` for full photo & video Quick Preview.
- **Regular iCloud-syncing albums:** Confirm a brand-new album (with automatic exact-name collision warning) or append to an existing writable album while automatically skipping duplicates.
- **Remembers your setup:** Persists your Date, Place, Time of day, and toolbar settings across launches (storing zero photo or album IDs).
- **Localized:** Automatically follows macOS language settings for English (`en`), Brazilian Portuguese (`pt-BR`), French (`fr`), and Spanish (`es`).

---

## Tour (Montreal Example)

### Full-Bleed MapKit Exploration
Click **Expand Map** to drag the mint pin directly over live photo clusters, double-click any cluster to snap the pin there without zooming, or press and hold to grow the radius smoothly.

<p align="center">
  <img src="docs/screenshots/expanded-map.jpg" alt="AlbumMint expanded MapKit view over Old Port of Montreal with translucent mint radius circle and live photo clusters" width="100%" />
</p>

### Review & Confirm Non-Destructively
Before touching Apple Photos, review exact photo/video counts, date span, and excluded outliers — then create a new album or append to an existing one with duplicate skipping.

<p align="center">
  <img src="docs/screenshots/confirm-album.jpg" alt="AlbumMint Create New Album confirmation sheet over dimmed Montreal photo grid" width="100%" />
</p>

*(All screenshots above were captured in offline `--demo` mode using synthetic Montreal photography — no personal photo library data is included in this repository.)*

---

## Install in 60 Seconds

### Requirements
- **macOS 26.0+** on **Apple Silicon (`arm64`)**
- **Xcode** or **Xcode Command Line Tools** (`xcode-select --install`)

### Build & Install to `~/Applications/AlbumMint.app`

```zsh
git clone https://github.com/brunodalarosa/album-mint.git
cd album-mint
./scripts/build.zsh
```

That single script generates `AppIcon.icns`, builds the optimized `release` binary, ad-hoc codesigns the sandboxed `.app` bundle, runs the non-destructive binary audit, and installs **`~/Applications/AlbumMint.app`**.

Launch it from Spotlight, Finder, or terminal:

```zsh
open ~/Applications/AlbumMint.app
```

> **First-launch notes:**
> - Because local builds are ad-hoc signed, macOS may ask you to approve opening it under **System Settings → Privacy & Security** on first launch.
> - **Zero-filter privacy guard:** AlbumMint does **not** request Apple Photos access on launch. It waits until you turn on Date, Place, or Time of day before asking PhotoKit to read metadata.

---

## Try It Without Granting Photos Access (Demo Mode)

Want to test the UI, explore Montreal photo clusters, or reproduce a screen for a bug report or pull request without touching your real library? Launch with `--demo`:

```zsh
open -n ~/Applications/AlbumMint.app --args --demo
```

Built-in demo flags for jumping straight to a screen (great for PR screenshots):

| Command | Opens directly to |
| --- | --- |
| `open -n ~/Applications/AlbumMint.app --args --demo` | Fresh launch with the `Welcome to AlbumMint` sheet |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-grid` | Montreal dry-run masonry grid with 1 excluded outlier |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-map` | Full-bleed Montreal MapKit view with live photo clusters |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-confirm` | `Create New Album` confirmation sheet over the grid |

To preview a specific localization without changing your Mac's language settings (for example, Brazilian Portuguese):

```zsh
open -n ~/Applications/AlbumMint.app --args --demo -AppleLanguages '(pt-BR)' -AppleLocale pt_BR
```

---

## Provably Non-Destructive

AlbumMint is built to be **mechanically incapable of deleting or altering your photos**:

- **Strict App Sandbox:** Signed with only `app-sandbox`, `personal-information.photos-library`, and `network.client` (for Apple MapKit tiles & address search). No general filesystem, server, or automation entitlements.
- **Single isolated writer:** Every PhotoKit write lives in `Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift` and is restricted exclusively to `PHAssetCollectionChangeRequest` (creating an album or adding assets to a regular user album).
- **Automated Mach-O binary audit:** Every build runs `scripts/audit.zsh`, which inspects both Swift sources and the compiled Mach-O symbol/selector tables to prove the binary contains **zero** destructive PhotoKit selectors (`deleteAssets:`, `removeAssets:`, `deleteAssetCollections:`, `setHidden:`, `setFavorite:`, `setLocation:`, `setCreationDate:`, etc.).

Verify the audit yourself anytime:

```zsh
./scripts/audit.zsh --self-test
./scripts/audit.zsh --audit-sources .
./scripts/audit.zsh --audit-app ~/Applications/AlbumMint.app
```

---

## Contributing

Contributions, bug reports, translations, and ideas are very welcome! Whether it's a tiny UI polish, a new language, or a roadmap feature, AlbumMint is designed to be easy to jump into.

### Project Structure

| Module | Responsibility | Import boundary |
| --- | --- | --- |
| `Sources/AlbumMintCore/` | Pure models, Date/Place/Time filter engine, Haversine math, map clustering, duplicate-safe write planner, persistence & localization resources | `Foundation` only (no SwiftUI / PhotoKit) |
| `Sources/AlbumMintPhotoKit/` | Metadata-only `PHAsset` reader, isolated `PhotoKitAlbumWriter.swift`, and offline `--demo` library | `Photos`, `AppKit`, `AVFoundation` |
| `Sources/AlbumMintApp/` | macOS 26+ Liquid Glass SwiftUI views, `AppViewModel`, MapKit gesture bridge, Welcome & Help sheets | SwiftUI, MapKit, AppKit, AVKit |
| `Tests/AlbumMintCoreTests/` | Fast offline unit tests (zero real Photos access required) | XCTest |
| `scripts/` | `build.zsh`, `audit.zsh`, `make_app_icon.zsh`, `benchmark.zsh` | macOS `zsh` (`arm64`, BSD tools) |

### Good Places to Jump In
- **Travel-timezone GPS lookup:** Match `Time of day` against each photo's local capture timezone (via offline GPS-to-timezone lookup) instead of Mac local time.
- **Saved filter presets:** Save and recall named Date + Place + Time recipes locally.
- **More languages:** Add new `.lproj` translations alongside `en`, `pt-BR`, `fr`, and `es` (`LocalizationTests` automatically validates key parity and format placeholders).
- **Keyboard & accessibility polish:** Shortcuts, VoiceOver refinements, and layout testing.

### Before Opening a Pull Request

AlbumMint uses **Gitflow** — please branch from `develop` (`feature/<name>` or `bugfix/<name>`) rather than `main`. See [CONTRIBUTING.md](CONTRIBUTING.md) for the full branch and release guide.

Run the full local verification suite before submitting:

```zsh
swift test
./scripts/build.zsh --no-install
./scripts/audit.zsh --self-test
./scripts/audit.zsh --audit-sources .
./scripts/audit.zsh --audit-app dist/AlbumMint.app
```

For UI changes, include a short before/after screenshot captured with `--demo` flags so reviewers can verify the change visually without exposing real photos.

### Performance Benchmark

Measure filtering and clustering throughput against 100,000 synthetic metadata records (offline, median of 7 optimized runs):

```zsh
./scripts/benchmark.zsh
```

---

## License

MIT License — see [LICENSE](LICENSE).

Designed by **Bruno Dala Rosa** · Proudly OpenSource.
