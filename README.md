<p align="center">
  <img src="docs/screenshots/app-icon.png" alt="AlbumMint app icon" width="112" height="112" />
</p>

<h1 align="center">AlbumMint</h1>

<p align="center">
  <strong>Create iCloud-syncing Apple Photos albums by date, place on a map, and time of day — preview every photo first, completely private, and incapable of deleting anything.</strong>
</p>

<p align="center">
  macOS 26+ (Apple Silicon) · 100% On-Device &amp; Private · Zero Telemetry · Non-Destructive · Open Source (MIT)
</p>

<p align="center">
  <img src="docs/screenshots/dry-run-grid.jpg" alt="AlbumMint live preview grid filtering Montreal photos by Date and Place" width="100%" />
</p>

---

## Why AlbumMint?

Apple Photos Smart Albums are great, except they **don't sync to iPhone or iPad** and **can't filter by a map area or time of day**.

AlbumMint fills that gap natively on macOS 26+ — turn *"all my morning workouts at the gym this year"* or *"every evening photo from our Montreal trip"* into a regular Apple Photos album in seconds:

- **Combine 3 toggleable filters:**
  - **Date:** Pick any inclusive date range (`From` → `Through`, defaulting to `Last 30d`) or jump in one click (`This year`, `Last 30d`, `Last year`).
  - **Place (interactive map):** Search any address or landmark, drag the pin smoothly, double-click anywhere on the map or on a photo cluster to move the pin, or press and hold to expand the radius (`50 m` – `50 km`, default `250 m`).
  - **Time of day:** Match any clock window in your Mac's local time — including overnight ranges like `9:00 PM → 3:00 AM`.
- **Preview everything before saving:** Browse matching photos and videos in a clean masonry grid (`2…6` columns), hide screenshots, slice by Photos or Videos, click outliers to leave them out, and press `Space` for full Quick Preview (including video playback).
- **Regular iCloud-syncing albums:** Create a brand-new album (with automatic duplicate-name warnings) or add to an existing album while automatically skipping photos that are already there.
- **Remembers your setup:** Restores your last filters and layout next time you open the app — without ever storing photo IDs, thumbnails, or album names.
- **Speaks your language:** Automatically follows macOS language settings for English (`en`), Brazilian Portuguese (`pt-BR`), French (`fr`), and Spanish (`es`).

---

## Tour (Montreal Example)

### Explore Photos on an Interactive Map
Click **Expand Map** to drag the pin directly over photo clusters, double-click any cluster to snap the pin there, or press and hold to grow the radius smoothly.

<p align="center">
  <img src="docs/screenshots/expanded-map.jpg" alt="AlbumMint expanded interactive map over Old Port of Montreal with mint radius circle and photo clusters" width="100%" />
</p>

### Review Before Creating
Before touching Apple Photos, review the exact photo and video counts, date range, and excluded outliers — then create a new album or add to an existing one with automatic duplicate skipping.

<p align="center">
  <img src="docs/screenshots/confirm-album.jpg" alt="AlbumMint Create New Album confirmation sheet over dimmed Montreal photo grid" width="100%" />
</p>

*(All screenshots above were captured in offline demo mode using synthetic Montreal photography — no personal photos are included in this repository.)*

---

## Private & Safe by Design

Your photo library is deeply personal. AlbumMint is **private by default** and **mechanically incapable of deleting or modifying your photos**:

- **Zero telemetry, zero tracking:** No analytics, no crash reporters, no usage metrics, no accounts, and zero third-party SDKs. Nothing is ever collected or phoned home.
- **100% on-device photo processing:** Your photos, dates, GPS locations, and album names never leave your Mac. The only network access the app can use is Apple Maps for map tiles and address search when you use the Place filter — your photo library data is never sent anywhere.
- **Asks for Photos access only when needed:** Launching AlbumMint does not prompt for Apple Photos access. It waits until you turn on Date, Place, or Time of day, and saved preferences remember only your filter configuration — never photo IDs, thumbnails, or album titles.
- **Strict macOS App Sandbox:** Signed with only `app-sandbox`, `personal-information.photos-library`, and `network.client` (for Apple Maps). No general filesystem, server, or automation permissions.
- **Audited non-destructive writes:** Every PhotoKit write is isolated to `Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift` (only creating regular albums or adding photos to them). Every build runs `scripts/audit.zsh`, which inspects both Swift sources and the compiled Mach-O binary to prove **zero** destructive selectors (`deleteAssets:`, `removeAssets:`, `deleteAssetCollections:`, `setHidden:`, `setFavorite:`, `setLocation:`, `setCreationDate:`, etc.) exist in the app.

Verify the audit yourself anytime:

```zsh
./scripts/audit.zsh --self-test
./scripts/audit.zsh --audit-sources .
./scripts/audit.zsh --audit-app ~/Applications/AlbumMint.app
```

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
> - AlbumMint won't ask for Apple Photos access until you toggle on Date, Place, or Time of day.

---

## Try It Without Granting Photos Access (Demo Mode)

Want to test the app, explore Montreal photo clusters, or reproduce a screen for a bug report or pull request without touching your real library? Launch with `--demo`:

```zsh
open -n ~/Applications/AlbumMint.app --args --demo
```

Built-in demo flags for jumping straight to a screen (great for PR screenshots):

| Command | Opens directly to |
| --- | --- |
| `open -n ~/Applications/AlbumMint.app --args --demo` | Fresh launch with the `Welcome to AlbumMint` sheet |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-grid` | Montreal preview grid with 1 excluded outlier |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-map` | Full-bleed Montreal map view with live photo clusters |
| `open -n ~/Applications/AlbumMint.app --args --demo --demo-confirm` | `Create New Album` confirmation sheet over the grid |

To preview a specific localization without changing your Mac's language settings (for example, Brazilian Portuguese):

```zsh
open -n ~/Applications/AlbumMint.app --args --demo -AppleLanguages '(pt-BR)' -AppleLocale pt_BR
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
