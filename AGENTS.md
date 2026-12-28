# AlbumMint — Agent Guide

- **Branching (Gitflow):** Never develop directly on `main`. `main` holds release-ready tagged commits only (`vX.Y.Z`). Start new work on `feature/<slug>` or `bugfix/<slug>` branched from `develop`, and merge back into `develop`. Cut releases from `develop` via `release/vX.Y.Z` → `main` + tag + back-merge into `develop`.
- **Platform & Visual Language:** Target macOS 26.0+ (`arm64`) with native SwiftUI Liquid Glass. Keep the codebase clean, original, and MIT-ready (no code copied from `private-photos-cleanup`).
- **Non-Destructive Boundary:** Keep all PhotoKit writes strictly inside `Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift`. Never introduce destructive selectors (including ObjC collisions like `CALayer.isHidden` / `setHidden:`) or relax `scripts/audit.zsh`.
- **Localization:** Any new `L10n.text(...)` string must be added to all 4 `Localizable.strings` files (`en`, `pt-BR`, `fr`, `es`) so `LocalizationTests` passes.
- **Required Verification:** Before merging or cutting a release:
  ```zsh
  swift test
  ./scripts/build.zsh --no-install
  ./scripts/audit.zsh --self-test
  ./scripts/audit.zsh --audit-sources .
  ./scripts/audit.zsh --audit-app dist/AlbumMint.app
  ```
