# Contributing to AlbumMint

AlbumMint uses **Gitflow** so `main` always stays release-ready while new features and fixes evolve safely.

## Branching Model

| Branch | Purpose | Branches from | Merges into |
| --- | --- | --- | --- |
| `main` | Release-ready production state only (every release tagged `vX.Y.Z`) | — | — |
| `develop` | Active integration branch for upcoming releases | `main` | `release/*` → `main` |
| `feature/<slug>` | New features and enhancements | `develop` | `develop` |
| `bugfix/<slug>` | Non-urgent fixes for upcoming releases | `develop` | `develop` |
| `release/vX.Y.Z` | Final version bump, changelog, audit, and stabilization | `develop` | `main` (tagged `vX.Y.Z`) + `develop` |
| `hotfix/vX.Y.Z` | Urgent fixes for the current release on `main` | `main` | `main` (tagged `vX.Y.Z`) + `develop` |

### Day-to-day feature workflow

```zsh
git checkout develop && git pull --ff-only
git checkout -b feature/my-improvement
# ... implement, test, audit ...
git checkout develop
git merge --no-ff feature/my-improvement
git branch -d feature/my-improvement
git push origin develop
```

### Cutting a release (`vX.Y.Z`)

```zsh
git checkout develop && git pull --ff-only
git checkout -b release/v1.1.0
# 1. Bump CFBundleVersion / CFBundleShortVersionString in scripts/build.zsh
# 2. Move entries from [Unreleased] to [1.1.0] in CHANGELOG.md
# 3. Run full verification:
swift test
./scripts/build.zsh --no-install
./scripts/audit.zsh --self-test
./scripts/audit.zsh --audit-sources .
./scripts/audit.zsh --audit-app dist/AlbumMint.app
# 4. Merge to main, tag, and back-merge to develop:
git checkout main && git merge --no-ff release/v1.1.0
git tag -a v1.1.0 -m "AlbumMint v1.1.0"
git checkout develop && git merge --no-ff release/v1.1.0
git branch -d release/v1.1.0
git push origin main develop v1.1.0
```

## Non-Destructive Safety Contract & Module Boundaries

- **`AlbumMintCore`** stays pure Swift (`Foundation` only — no `Photos`, `SwiftUI`, or `AppKit` imports).
- All PhotoKit writes must stay isolated in `Sources/AlbumMintPhotoKit/PhotoKitAlbumWriter.swift`.
- `scripts/audit.zsh` enforces zero destructive PhotoKit APIs (`deleteAssets:`, `removeAssets:`, `deleteAssetCollections:`, `setHidden:`, etc.) across both source and Mach-O binary. Do not weaken the allowlist.
- Any new `L10n.text(...)` string must be added to all 4 `.lproj/Localizable.strings` files (`en`, `pt-BR`, `fr`, `es`) so `LocalizationTests` passes.
- Keep `core.autocrlf=input` in Git and keep all helper scripts compatible with macOS `zsh` (`arm64`, BSD `sed`/`grep`).

## Pull Request Checklist

- Branch from `develop` (`feature/<slug>` or `bugfix/<slug>`), keeping PRs focused.
- Add or update unit tests in `Tests/AlbumMintCoreTests/` for behavior or edge-case changes.
- Run `swift test`, `./scripts/build.zsh --no-install`, and all 3 `scripts/audit.zsh` checks.
- For visual/UI changes, attach a screenshot or short recording captured in `--demo` mode (`--demo-grid`, `--demo-map`, `--demo-confirm`).
