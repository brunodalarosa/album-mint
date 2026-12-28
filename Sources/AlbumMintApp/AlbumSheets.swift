import AlbumMintCore
import SwiftUI

struct ConfirmNewAlbumSheet: View {
    @Bindable var viewModel: AppViewModel
    @State private var albumTitle: String = ""
    @FocusState private var isTitleFieldFocused: Bool

    private var trimmedTitle: String {
        albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var collisions: [PhotoAlbumSummary] {
        viewModel.exactNameCollisions(for: albumTitle)
    }

    private var mediaCounts: (photos: Int, videos: Int) {
        viewModel.finalMediaCounts
    }

    private var dateSpanText: String {
        MintTheme.formattedDateSpan(viewModel.finalDateSpan)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(L10n.text("Create New Album"), systemImage: "rectangle.stack.badge.plus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(MintTheme.accent)
                Spacer()
                Button {
                    viewModel.dismissSheet()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("Close"))
                .disabled(viewModel.isWritingAlbum)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.text("Album Name"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                TextField(L10n.text("e.g., Montreal Weekend"), text: $albumTitle)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFieldFocused)
                    .onSubmit {
                        if !trimmedTitle.isEmpty && viewModel.canWriteSelection {
                            Task { await viewModel.createNewAlbum(title: albumTitle) }
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text("Included Media"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(MintTheme.formattedBreakdown(photos: mediaCounts.photos, videos: mediaCounts.videos))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                HStack {
                    Text(L10n.text("Date Span"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(dateSpanText)
                        .font(.subheadline)
                }
                if viewModel.excludedMatchedCount > 0 {
                    HStack {
                        Text(L10n.text("Excluded Outliers"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(viewModel.excludedMatchedCount.formatted())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if let firstCollision = collisions.first {
                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        L10n.text("An album named “\(firstCollision.title)” already exists (\(L10n.items(firstCollision.assetCount)))."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)

                    Text(L10n.text("You can append these items to the existing album (duplicates skipped automatically) or create a second album with the same name."))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Button(L10n.text("Add to Existing ‘\(firstCollision.title)’")) {
                            Task {
                                await viewModel.appendSelectedItems(to: firstCollision)
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .tint(MintTheme.accent)
                        .disabled(!viewModel.canWriteSelection)

                        Button(L10n.text("Create New Anyway")) {
                            Task {
                                await viewModel.createNewAlbum(title: albumTitle)
                            }
                        }
                        .buttonStyle(.glass)
                        .disabled(trimmedTitle.isEmpty || !viewModel.canWriteSelection)
                    }
                }
                .padding(12)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let error = viewModel.sheetWriteError {
                Label(error, systemImage: "xmark.octagon.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Button(L10n.text("Cancel")) {
                    viewModel.dismissSheet()
                }
                .buttonStyle(.glass)
                .disabled(viewModel.isWritingAlbum)

                Spacer()

                if viewModel.isWritingAlbum {
                    ProgressView()
                        .controlSize(.small)
                }

                Button(L10n.text("Create Album (\(viewModel.finalCount))")) {
                    Task {
                        await viewModel.createNewAlbum(title: albumTitle)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(MintTheme.accent)
                .disabled(trimmedTitle.isEmpty || !viewModel.canWriteSelection)
            }
        }
        .padding(20)
        .frame(width: 470)
        .onAppear {
            isTitleFieldFocused = true
        }
    }
}

struct AddToExistingAlbumSheet: View {
    @Bindable var viewModel: AppViewModel
    @State private var searchText: String = ""
    @State private var selectedAlbumID: String?
    private struct PreviewKey: Equatable {
        let albumID: String?
        let revision: Int
    }

    @State private var checkedKey: PreviewKey?
    @State private var appendPlan: AlbumWritePlanner.AppendPlan?
    @FocusState private var isSearchFocused: Bool

    private var filteredAlbums: [PhotoAlbumSummary] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return viewModel.writableAlbums }
        return viewModel.writableAlbums.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var selectedAlbum: PhotoAlbumSummary? {
        guard let selectedAlbumID else { return nil }
        return viewModel.writableAlbums.first(where: { $0.id == selectedAlbumID })
    }

    private var previewKey: PreviewKey {
        PreviewKey(albumID: selectedAlbum?.id, revision: viewModel.selectionRevision)
    }

    private var isLoadingMembership: Bool {
        selectedAlbum != nil && checkedKey != previewKey
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(L10n.text("Add to Existing Album"), systemImage: "folder.badge.plus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(MintTheme.accent)
                Spacer()
                Button {
                    viewModel.dismissSheet()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("Close"))
                .disabled(viewModel.isWritingAlbum)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.text("Filter writable albums…"), text: $searchText)
                    .textFieldStyle(.plain)
                    .focused($isSearchFocused)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("Clear search"))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Group {
                if viewModel.isLoadingAlbums && viewModel.writableAlbums.isEmpty {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text(L10n.text("Loading writable albums…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 190)
                } else if filteredAlbums.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "rectangle.stack")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.writableAlbums.isEmpty ? L10n.text("No writable user albums found.") : L10n.text("No matching albums."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 190)
                } else {
                    List(filteredAlbums, selection: $selectedAlbumID) { album in
                        HStack {
                            Image(systemName: "rectangle.stack.fill")
                                .foregroundStyle(selectedAlbumID == album.id ? MintTheme.accent : .secondary)
                            Text(album.title)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(album.assetCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 2)
                        .tag(album.id)
                    }
                    .listStyle(.inset)
                    .frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if let selectedAlbum {
                HStack(spacing: 8) {
                    if isLoadingMembership {
                        ProgressView()
                            .controlSize(.small)
                        Text(L10n.text("Checking “\(selectedAlbum.title)” for duplicates…"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let plan = appendPlan {
                        Image(systemName: plan.assetIDsToAdd.isEmpty ? "checkmark.circle" : "sparkles")
                            .foregroundStyle(MintTheme.accent)
                        Text(L10n.text("Add \(plan.assetIDsToAdd.count) new · \(plan.skippedDuplicateCount) already in album skipped"))
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MintTheme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let error = viewModel.sheetWriteError {
                Label(error, systemImage: "xmark.octagon.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Button(L10n.text("Cancel")) {
                    viewModel.dismissSheet()
                }
                .buttonStyle(.glass)
                .disabled(viewModel.isWritingAlbum)

                Spacer()

                if viewModel.isWritingAlbum {
                    ProgressView()
                        .controlSize(.small)
                }

                Button(addButtonTitle) {
                    guard let selectedAlbum else { return }
                    Task {
                        await viewModel.appendSelectedItems(to: selectedAlbum)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(MintTheme.accent)
                .disabled(selectedAlbum == nil || !viewModel.canWriteSelection || isLoadingMembership)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            isSearchFocused = true
        }
        .task(id: previewKey) {
            let key = previewKey
            checkedKey = nil
            appendPlan = nil
            guard let album = selectedAlbum else { return }
            viewModel.sheetWriteError = nil
            let ids = await viewModel.existingAssetIDs(in: album)
            guard !Task.isCancelled, key == previewKey else { return }
            if let ids {
                appendPlan = viewModel.appendPlan(for: album, existingIDs: ids)
            }
            checkedKey = key
        }
    }

    private var addButtonTitle: String {
        if !isLoadingMembership, let plan = appendPlan {
            return plan.assetIDsToAdd.count == 1 ? L10n.text("Add 1 New Item") : L10n.text("Add \(plan.assetIDsToAdd.count) New Items")
        }
        return L10n.text("Add to Album")
    }
}
