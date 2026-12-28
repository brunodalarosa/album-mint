import AlbumMintCore
import AppKit
import SwiftUI

struct MasonryPhotoGridView: View {
    @Bindable var viewModel: AppViewModel
    @FocusState.Binding var focusedField: AppFocusField?
    @FocusState private var isGridFocused: Bool

    var body: some View {
        Group {
            if (viewModel.isLoadingLibrary || viewModel.isEvaluating) && viewModel.matchedItems.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text(L10n.text("Scanning photo metadata…"))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadError = viewModel.libraryLoadError, viewModel.matchedItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 34))
                        .foregroundStyle(.orange)
                    Text(L10n.text("Could not load library metadata"))
                        .font(.headline)
                    Text(loadError)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button(L10n.text("Retry")) {
                        Task { await viewModel.reloadLibraryItems() }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(MintTheme.accent)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.matchedItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 38))
                        .foregroundStyle(MintTheme.accent.opacity(0.8))
                    Text(L10n.text("No matching photos or videos"))
                        .font(.title3.weight(.semibold))
                    Text(L10n.text("Try widening the date range, expanding the place radius, or adjusting the time window."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    if viewModel.isPlaceEnabled && viewModel.missingGPSCount > 0 {
                        Text(L10n.text("The Place filter excluded items without GPS (\(viewModel.missingGPSCount))."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let columns = viewModel.layout.columns
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(0..<columns.count, id: \.self) { colIndex in
                                LazyVStack(spacing: 10) {
                                    ForEach(columns[colIndex]) { item in
                                        MasonryPhotoTile(
                                            item: item,
                                            viewModel: viewModel,
                                            onTileSelected: {
                                                focusedField = nil
                                                isGridFocused = true
                                                viewModel.toggleExclusion(for: item.id)
                                            },
                                            onQuickPreview: {
                                                focusedField = nil
                                                viewModel.openQuickPreview(for: item.id)
                                            }
                                        )
                                        .id(item.id)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 108)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .all)
                    .focusable()
                    .focused($isGridFocused)
                    .focusEffectDisabled()
                    .onKeyPress(.leftArrow) {
                        guard canHandleGridNavigation else { return .ignored }
                        viewModel.moveFocus(.left)
                        return .handled
                    }
                    .onKeyPress(.rightArrow) {
                        guard canHandleGridNavigation else { return .ignored }
                        viewModel.moveFocus(.right)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard canHandleGridNavigation else { return .ignored }
                        viewModel.moveFocus(.up)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        guard canHandleGridNavigation else { return .ignored }
                        viewModel.moveFocus(.down)
                        return .handled
                    }
                    .onChange(of: viewModel.focusedItemID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            scrollProxy.scrollTo(newID, anchor: .center)
                        }
                    }
                    .onAppear {
                        if focusedField == nil
                            && viewModel.activeSheet == nil
                            && !viewModel.isQuickPreviewPresented
                            && !(NSApp.keyWindow?.firstResponder is NSTextView)
                        {
                            isGridFocused = true
                        }
                    }
                }
            }
        }
    }

    private var canHandleGridNavigation: Bool {
        viewModel.hasActivePrimaryFilter
            && !viewModel.isMapExpanded
            && viewModel.activeSheet == nil
            && !viewModel.isQuickPreviewPresented
            && focusedField == nil
            && !(NSApp.keyWindow?.firstResponder is NSTextView)
    }
}

private struct MasonryPhotoTile: View {
    let item: PhotoItem
    @Bindable var viewModel: AppViewModel
    let onTileSelected: () -> Void
    let onQuickPreview: () -> Void

    @State private var thumbnail: NSImage?
    @State private var isHovered = false

    private var isExcluded: Bool {
        viewModel.isExcluded(item.id)
    }

    private var isFocused: Bool {
        viewModel.focusedItemID == item.id
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: MintTheme.tileCornerRadius, style: .continuous)
                .fill(.quaternary.opacity(0.35))

            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .opacity(isExcluded ? 0.38 : 1.0)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .opacity(0.6)
            }

            VStack {
                HStack(alignment: .top) {
                    if isExcluded {
                        Text(L10n.text("Excluded"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .glassEffect(.regular, in: Capsule())
                    } else if !viewModel.hideScreenshots && item.isScreenshot {
                        Label(L10n.text("Screenshot"), systemImage: "camera.viewfinder")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: Capsule())
                    }
                    Spacer()
                    if isHovered || isFocused {
                        Button {
                            onQuickPreview()
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.glass)
                        .help(L10n.text("Quick Preview (Space)"))
                    }
                }

                Spacer()

                HStack {
                    if item.mediaKind == .video {
                        Label(
                            MintFormatting.durationLabel(seconds: item.durationSeconds),
                            systemImage: "play.fill"
                        )
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                    }
                    Spacer()
                }
            }
            .padding(8)
        }
        .aspectRatio(item.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: MintTheme.tileCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: MintTheme.tileCornerRadius, style: .continuous)
                .strokeBorder(
                    isFocused ? MintTheme.accent : .white.opacity(isHovered ? 0.35 : 0.12),
                    lineWidth: isFocused ? 2.5 : 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: MintTheme.tileCornerRadius, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            onTileSelected()
        }
        .task(id: item.id) {
            thumbnail = nil
            let image = await viewModel.loadThumbnail(for: item.id, targetSize: CGSize(width: 480, height: 480))
            guard !Task.isCancelled else { return }
            thumbnail = image
        }
        .animation(.easeInOut(duration: 0.15), value: isExcluded)
        .animation(.easeInOut(duration: 0.12), value: isHovered)
    }
}

struct BottomActionCapsule: View {
    @Bindable var viewModel: AppViewModel

    private var isDisabled: Bool {
        !viewModel.canWriteSelection
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    viewModel.openAddToExistingSheet()
                } label: {
                    Label(L10n.text("Add to existing…"), systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.glass)
                .disabled(isDisabled)

                Button {
                    viewModel.openConfirmNewAlbumSheet()
                } label: {
                    Text(L10n.text("Confirm new album (\(viewModel.finalCount))…"))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .buttonStyle(.glassProminent)
                .tint(MintTheme.accent)
                .disabled(isDisabled)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: Capsule())
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}
