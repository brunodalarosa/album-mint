import AlbumMintCore
import AppKit
import SwiftUI

struct HelpSheetView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                appIconBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("AlbumMint Help"))
                        .font(.title2.weight(.bold))
                    Text(L10n.text("Quick guide to filters, map gestures, shortcuts, and safe album minting."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, 18)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    helpSection(
                        title: L10n.text("Filters & Live Dry Run"),
                        symbol: "slider.horizontal.3"
                    ) {
                        HelpBulletRow(
                            label: L10n.text("Date"),
                            detail: L10n.text("Matches full inclusive calendar days (From → Through), with 1-click presets for This year, Last 30d, and Last year.")
                        )
                        HelpBulletRow(
                            label: L10n.text("Place"),
                            detail: L10n.text("Matches geotagged items inside the mint radius circle. Items without GPS are counted below the map so nothing hides silently.")
                        )
                        HelpBulletRow(
                            label: L10n.text("Time of day"),
                            detail: L10n.text("Matches inclusive clock minutes in local Mac time. Setting Start after End (e.g., 9:00 PM → 3:00 AM) wraps across midnight automatically.")
                        )
                        HelpBulletRow(
                            label: L10n.text("Zero-filter guard"),
                            detail: L10n.text("AlbumMint waits until at least one condition is enabled before reading Photos metadata, and remembers your setup between launches.")
                        )
                    }

                    helpSection(
                        title: L10n.text("Map Gestures & Shortcuts"),
                        symbol: "hand.draw"
                    ) {
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 9) {
                            HelpShortcutRow(
                                action: L10n.text("Drag mint pin"),
                                result: L10n.text("Move the filter center smoothly; results refresh 0.5 s after release")
                            )
                            HelpShortcutRow(
                                action: L10n.text("Double-click map or cluster"),
                                result: L10n.text("Drop the pin right there without zooming")
                            )
                            HelpShortcutRow(
                                action: L10n.text("Press & hold on map"),
                                result: L10n.text("Drop the pin and slowly grow the radius (50 m – 50 km)")
                            )
                            HelpShortcutRow(
                                action: L10n.text("Expand Map"),
                                result: L10n.text("Switch to a full-bleed Apple Map with floating search and radius controls")
                            )
                            HelpShortcutRow(
                                action: L10n.text("Click photo tile"),
                                result: L10n.text("Exclude or restore an outlier before minting")
                            )
                            HelpShortcutRow(
                                action: L10n.text("Space / Arrow keys"),
                                result: L10n.text("Open Quick Preview (photos & videos) and move across the grid")
                            )
                        }
                    }

                    helpSection(
                        title: L10n.text("Non-Destructive Albums"),
                        symbol: "checkmark.shield"
                    ) {
                        Text(L10n.text("Confirm new album creates an iCloud-syncing Apple Photos album (warning if an album with the exact same name already exists). Add to existing appends only new matches and skips duplicates automatically. AlbumMint never deletes, hides, or modifies your photos."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
            }
            .frame(maxHeight: 430)

            Divider()

            HStack {
                Button(L10n.text("Show Welcome…")) {
                    viewModel.openWelcomeSheet()
                }
                .buttonStyle(.glass)

                Spacer()

                Button(L10n.text("Done")) {
                    viewModel.dismissSheet()
                }
                .buttonStyle(.glassProminent)
                .tint(MintTheme.accent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 16)
        }
        .frame(width: 560)
    }

    @ViewBuilder
    private var appIconBadge: some View {
        if let icon = NSApp?.applicationIconImage {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 48, height: 48)
                .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
                .accessibilityHidden(true)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MintTheme.accent.opacity(0.16))
                    .frame(width: 46, height: 46)
                Image(systemName: "leaf.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(MintTheme.accent)
            }
            .accessibilityHidden(true)
        }
    }

    private func helpSection<Content: View>(
        title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(MintTheme.accent)

            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct HelpBulletRow: View {
    let label: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HelpShortcutRow: View {
    let action: String
    let result: String

    var body: some View {
        GridRow {
            Text(action)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(MintTheme.accent.opacity(0.14), in: Capsule())
                .fixedSize()

            Text(result)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
