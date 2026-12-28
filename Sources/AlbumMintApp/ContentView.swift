import AlbumMintCore
import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: AppViewModel
    @State private var placeSearch = PlaceSearchModel()
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @FocusState private var focusedField: AppFocusField?

    private var columnSliderBinding: Binding<Double> {
        Binding(
            get: { Double(viewModel.columnCount) },
            set: { viewModel.columnCount = Int($0.rounded()) }
        )
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            FilterSidebarView(
                viewModel: viewModel,
                placeSearch: placeSearch,
                focusedField: $focusedField
            )
            .navigationSplitViewColumnWidth(min: 310, ideal: 335, max: 380)
        } detail: {
            MainCanvasView(
                viewModel: viewModel,
                placeSearch: placeSearch,
                focusedField: $focusedField
            )
        }
        .navigationTitle("AlbumMint")
        .navigationSubtitle(matchSummaryText)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                if viewModel.isDemoMode {
                    Label(L10n.text("Demo Mode"), systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MintTheme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(MintTheme.accent.opacity(0.14), in: Capsule())
                        .help(L10n.text("Demo Mode"))
                }

                if viewModel.excludedMatchedCount > 0 {
                    Button(L10n.text("Restore all"), systemImage: "arrow.uturn.backward") {
                        viewModel.clearExclusions()
                    }
                    .help(L10n.text("Restore all"))
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.hideScreenshots.toggle()
                } label: {
                    Label(
                        L10n.text("Hide screenshots"),
                        systemImage: viewModel.hideScreenshots ? "eye.slash.fill" : "camera.viewfinder"
                    )
                }
                .buttonStyle(.glass)
                .tint(viewModel.hideScreenshots ? MintTheme.accent : nil)
                .help(L10n.text("Toggle excluding screenshots from matched items"))

                Picker(L10n.text("Media"), selection: $viewModel.mediaMode) {
                    ForEach(MediaFilterMode.allCases, id: \.self) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 195)
                .help(L10n.text("Filter by Photos, Videos, or All"))

                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: columnSliderBinding, in: 2...6, step: 1)
                        .frame(width: 82)
                        .tint(MintTheme.accent)
                        .disabled(viewModel.isMapExpanded || !viewModel.hasActivePrimaryFilter)
                    Text("\(viewModel.columnCount)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                }
                .padding(.horizontal, 6)
                .help(L10n.text("Grid column density (2–6)"))
            }
        }
        .sheet(item: $viewModel.activeSheet) { sheet in
            switch sheet {
            case .welcome:
                WelcomeSheetView(viewModel: viewModel)
            case .help:
                HelpSheetView(viewModel: viewModel)
            case .confirmNewAlbum:
                ConfirmNewAlbumSheet(viewModel: viewModel)
            case .addToExisting:
                AddToExistingAlbumSheet(viewModel: viewModel)
            }
        }
        .overlay {
            if viewModel.isQuickPreviewPresented {
                QuickPreviewOverlay(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if let toast = viewModel.statusToast {
                ToastBannerView(toast: toast) {
                    viewModel.dismissToast()
                }
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isQuickPreviewPresented)
        .animation(.spring(response: 0.28, dampingFraction: 0.85), value: viewModel.statusToast?.id)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await viewModel.refreshAuthorizationStatus()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            viewModel.flushPendingState()
        }
    }

    private var matchSummaryText: String {
        if viewModel.isAdjustingPlace || viewModel.isEvaluating {
            return L10n.text("Updating results…")
        }
        guard viewModel.hasActivePrimaryFilter else {
            return L10n.text("No active filters")
        }
        if viewModel.isLoadingLibrary {
            return L10n.text("Scanning photo metadata…")
        }
        if viewModel.excludedMatchedCount > 0 {
            return L10n.text("\(viewModel.finalCount) matching · \(viewModel.excludedMatchedCount) excluded")
        }
        return L10n.text("\(viewModel.finalCount) matching")
    }
}

private struct MainCanvasView: View {
    @Bindable var viewModel: AppViewModel
    @Bindable var placeSearch: PlaceSearchModel
    @FocusState.Binding var focusedField: AppFocusField?

    var body: some View {
        ZStack(alignment: .bottom) {
            if !viewModel.hasActivePrimaryFilter {
                ZeroFilterEmptyState(viewModel: viewModel)
            } else if viewModel.needsPhotosPermissionPrompt {
                PhotosPermissionPromptView(viewModel: viewModel)
            } else if viewModel.isMapExpanded {
                ExpandedMapView(
                    viewModel: viewModel,
                    placeSearch: placeSearch,
                    focusedField: $focusedField
                )
            } else {
                MasonryPhotoGridView(
                    viewModel: viewModel,
                    focusedField: $focusedField
                )
            }

            if viewModel.hasActivePrimaryFilter
                && !viewModel.needsPhotosPermissionPrompt
                && !viewModel.isMapExpanded
            {
                BottomActionCapsule(viewModel: viewModel)
                    .padding(.bottom, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .onKeyPress(.space) {
            guard viewModel.hasActivePrimaryFilter,
                  !viewModel.isMapExpanded,
                  viewModel.activeSheet == nil,
                  !viewModel.isQuickPreviewPresented,
                  focusedField == nil,
                  !(NSApp.keyWindow?.firstResponder is NSTextView)
            else {
                return .ignored
            }
            viewModel.openQuickPreviewForFocusedItem()
            return .handled
        }
    }
}

private struct ZeroFilterEmptyState: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(MintTheme.accent.opacity(0.14))
                    .frame(width: 78, height: 78)
                Image(systemName: "leaf.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(MintTheme.accent)
            }

            VStack(spacing: 6) {
                Text(L10n.text("Turn on a filter to start a dry run"))
                    .font(.title2.weight(.semibold))
                Text(L10n.text("AlbumMint waits until Date, Place, or Time of day is enabled before scanning your Photos metadata. Nothing in your library is ever deleted or modified."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        viewModel.isDateEnabled = true
                    } label: {
                        Label(L10n.text("Enable Date"), systemImage: "calendar")
                    }
                    .buttonStyle(.glass)

                    Button {
                        viewModel.isPlaceEnabled = true
                    } label: {
                        Label(L10n.text("Enable Place"), systemImage: "mappin.and.ellipse")
                    }
                    .buttonStyle(.glass)

                    Button {
                        viewModel.isTimeEnabled = true
                    } label: {
                        Label(L10n.text("Enable Time of day"), systemImage: "clock")
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PhotosPermissionPromptView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.badge.checkmark")
                .font(.system(size: 42))
                .foregroundStyle(MintTheme.accent)

            VStack(spacing: 6) {
                Text(L10n.text("Photos Access Needed"))
                    .font(.title2.weight(.semibold))
                Text(statusDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 430)
            }

            HStack(spacing: 12) {
                if viewModel.authorizationStatus == .notDetermined {
                    Button(L10n.text("Grant Photos Access")) {
                        Task {
                            await viewModel.requestPhotosAccessAndLoad()
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(MintTheme.accent)
                } else {
                    Button(L10n.text("Open System Settings")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(MintTheme.accent)

                    Button(L10n.text("Check Again")) {
                        Task {
                            await viewModel.refreshAuthorizationStatus()
                        }
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(32)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusDescription: String {
        switch viewModel.authorizationStatus {
        case .notDetermined:
            return L10n.text("Grant access so AlbumMint can read photo timestamps and locations for your dry run and create albums you confirm.")
        case .denied, .restricted:
            return L10n.text("Photos access is currently disabled for AlbumMint. Enable it in System Settings → Privacy & Security → Photos.")
        case .authorized, .limited:
            return ""
        }
    }
}

private struct ToastBannerView: View {
    let toast: StatusToast
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(toast.isError ? .red : MintTheme.accent)
                .font(.title3)

            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title)
                    .font(.subheadline.weight(.semibold))
                if let detail = toast.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("Close"))
            .padding(.leading, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
