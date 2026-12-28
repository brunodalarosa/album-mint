import AlbumMintCore
import AppKit
import SwiftUI

struct WelcomeSheetView: View {
    @Bindable var viewModel: AppViewModel
    @State private var dontShowAgainForVersion: Bool
    @State private var didExplicitlyDismiss = false

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self._dontShowAgainForVersion = State(initialValue: viewModel.isWelcomeDismissedForCurrentVersion)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                appIconHero
                Text(L10n.text("Welcome to AlbumMint"))
                    .font(.system(size: 28, weight: .bold))
                    .multilineTextAlignment(.center)
                Text(L10n.text("Build Apple Photos albums from live filters — without ever deleting a photo."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }
            .padding(.top, 32)
            .padding(.bottom, 26)

            VStack(alignment: .leading, spacing: 20) {
                WelcomeFeatureRow(
                    symbol: "slider.horizontal.3",
                    title: L10n.text("Filter by Date, Place, and Time"),
                    description: L10n.text("Toggle any mix of conditions in the sidebar. AlbumMint waits until a filter is active before reading photo metadata.")
                )
                WelcomeFeatureRow(
                    symbol: "mappin.and.ellipse",
                    title: L10n.text("Pin & Resize Directly on the Map"),
                    description: L10n.text("Search an address, drag the pin smoothly, double-click anywhere to move it, or press and hold to grow the radius.")
                )
                WelcomeFeatureRow(
                    symbol: "rectangle.stack.badge.plus",
                    title: L10n.text("Preview Safely, Mint Non-Destructively"),
                    description: L10n.text("Click matches to exclude them or press Space to preview, then create a new album or append while skipping duplicates.")
                )
            }
            .frame(maxWidth: 424, alignment: .leading)
            .padding(.bottom, 26)

            Divider()
                .padding(.bottom, 18)

            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Toggle(
                        L10n.text("Don’t show this again for this version"),
                        isOn: $dontShowAgainForVersion
                    )
                    .toggleStyle(.checkbox)
                    .tint(MintTheme.accent)

                    Text("v\(viewModel.appVersion)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }

                Button {
                    didExplicitlyDismiss = true
                    viewModel.dismissWelcome(dontShowAgainForVersion: dontShowAgainForVersion)
                } label: {
                    Text(L10n.text("Continue"))
                        .font(.headline)
                        .frame(minWidth: 210)
                }
                .buttonStyle(.glassProminent)
                .tint(MintTheme.accent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 26)
        }
        .padding(.horizontal, 36)
        .frame(width: 510)
        .onDisappear {
            if !didExplicitlyDismiss {
                viewModel.dismissWelcome(dontShowAgainForVersion: dontShowAgainForVersion)
            }
        }
    }

    @ViewBuilder
    private var appIconHero: some View {
        if let icon = NSApp?.applicationIconImage {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 76, height: 76)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                .accessibilityHidden(true)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [MintTheme.freshMint, MintTheme.accent, MintTheme.deepMint],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                Image(systemName: "leaf.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
        }
    }
}

private struct WelcomeFeatureRow: View {
    let symbol: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(MintTheme.accent.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(MintTheme.accent)
                    .symbolRenderingMode(.hierarchical)
            }
            .padding(.top, 2)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
