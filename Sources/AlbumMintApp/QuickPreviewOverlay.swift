import AlbumMintCore
import AlbumMintPhotoKit
import AppKit
import AVFoundation
import AVKit
import SwiftUI

struct QuickPreviewOverlay: View {
    @Bindable var viewModel: AppViewModel

    @State private var loadedImage: NSImage?
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var player = AVPlayer()
    @State private var hasActiveVideo = false
    @FocusState private var isOverlayFocused: Bool

    private var currentItem: PhotoItem? {
        viewModel.quickPreviewItem
    }

    private var currentIndex: Int? {
        viewModel.quickPreviewIndex
    }

    private var canGoPrevious: Bool {
        guard let currentIndex else { return false }
        return currentIndex > 0
    }

    private var canGoNext: Bool {
        guard let currentIndex else { return false }
        return currentIndex < viewModel.matchedItems.count - 1
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissOverlay()
                }

            if let item = currentItem {
                VStack(spacing: 14) {
                    topBar(for: item)

                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.black.opacity(0.35))

                        if isLoading {
                            ProgressView()
                                .controlSize(.large)
                                .tint(.white)
                        } else if hasActiveVideo {
                            VideoPlayer(player: player)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else if let loadedImage {
                            Image(nsImage: loadedImage)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .padding(8)
                        } else if loadFailed {
                            VStack(spacing: 8) {
                                Image(systemName: "photo.badge.exclamationmark")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text(L10n.text("Preview unavailable"))
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack {
                            Button {
                                navigate(offset: -1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.title3.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.glass)
                            .accessibilityLabel(L10n.text("Previous item"))
                            .disabled(!canGoPrevious)
                            .opacity(canGoPrevious ? 1.0 : 0.35)

                            Spacer()

                            Button {
                                navigate(offset: 1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.title3.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.glass)
                            .accessibilityLabel(L10n.text("Next item"))
                            .disabled(!canGoNext)
                            .opacity(canGoNext ? 1.0 : 0.35)
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    bottomBar(for: item)
                }
                .padding(24)
                .task(id: item.id) {
                    await loadContent(for: item)
                }
            }
        }
        .focusable()
        .focused($isOverlayFocused)
        .focusEffectDisabled()
        .onAppear {
            isOverlayFocused = true
        }
        .onDisappear {
            tearDownPlayer()
        }
        .onKeyPress(.escape) {
            dismissOverlay()
            return .handled
        }
        .onKeyPress(.space) {
            dismissOverlay()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            if canGoPrevious {
                navigate(offset: -1)
            }
            return .handled
        }
        .onKeyPress(.rightArrow) {
            if canGoNext {
                navigate(offset: 1)
            }
            return .handled
        }
    }

    private func topBar(for item: PhotoItem) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: item.mediaKind == .video ? "video.fill" : "photo.fill")
                        .foregroundStyle(MintTheme.accent)
                    if let date = item.creationDate {
                        Text(MintTheme.formattedDateTime(date))
                            .font(.subheadline.weight(.medium))
                    } else {
                        Text(L10n.text("Undated item"))
                            .font(.subheadline.weight(.medium))
                    }
                    if item.isScreenshot {
                        Text(L10n.text("Screenshot"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    if let idx = currentIndex {
                        Text(L10n.text("· \(idx + 1) of \(viewModel.matchedItems.count)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: Capsule())

                Spacer()

                Button {
                    dismissOverlay()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .help(L10n.text("Close Quick Preview (Esc / Space)"))
            }
        }
    }

    private func bottomBar(for item: PhotoItem) -> some View {
        let isExcluded = viewModel.isExcluded(item.id)
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                if let coord = item.coordinate {
                    Label(MintTheme.formattedCoordinate(coord), systemImage: "location.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassEffect(.regular, in: Capsule())
                }

                Button {
                    viewModel.toggleExclusion(for: item.id)
                } label: {
                    Label(
                        isExcluded ? L10n.text("Restore to Album") : L10n.text("Exclude from Album"),
                        systemImage: isExcluded ? "plus.circle.fill" : "minus.circle"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .tint(isExcluded ? MintTheme.accent : .orange)
            }
        }
    }

    private func navigate(offset: Int) {
        tearDownPlayer()
        viewModel.stepQuickPreview(offset: offset)
    }

    private func dismissOverlay() {
        tearDownPlayer()
        viewModel.closeQuickPreview()
    }

    private func tearDownPlayer() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        hasActiveVideo = false
    }

    private func loadContent(for item: PhotoItem) async {
        tearDownPlayer()
        loadedImage = nil
        loadFailed = false
        isLoading = true

        let content = await viewModel.loadQuickPreview(for: item)
        // A later selection may already own the player.
        guard !Task.isCancelled else { return }

        isLoading = false
        switch content {
        case .image(let image):
            hasActiveVideo = false
            loadedImage = image
        case .playerItem(let playerItem):
            loadedImage = nil
            hasActiveVideo = true
            player.replaceCurrentItem(with: playerItem)
            player.play()
        case nil:
            hasActiveVideo = false
            loadFailed = true
        }
    }
}
