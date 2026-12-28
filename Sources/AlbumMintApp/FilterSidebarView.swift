import AlbumMintCore
import MapKit
import SwiftUI

struct FilterSidebarView: View {
    @Bindable var viewModel: AppViewModel
    @Bindable var placeSearch: PlaceSearchModel
    @FocusState.Binding var focusedField: AppFocusField?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                DateFilterCard(viewModel: viewModel)
                PlaceFilterCard(
                    viewModel: viewModel,
                    placeSearch: placeSearch,
                    focusedField: $focusedField
                )
                TimeOfDayFilterCard(viewModel: viewModel)
            }
            .padding(12)
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
    }
}

private struct DateFilterCard: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.text("Date"), systemImage: "calendar")
                    .font(.headline)
                    .foregroundStyle(viewModel.isDateEnabled ? MintTheme.accent : .primary)
                Spacer()
                Toggle(L10n.text("Date"), isOn: $viewModel.isDateEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MintTheme.accent)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.text("From"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .leading)
                    DatePicker(
                        L10n.text("From"),
                        selection: $viewModel.dateFrom,
                        displayedComponents: .date
                    )
                    .labelsHidden()
                }

                HStack {
                    Text(L10n.text("Through"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .leading)
                    DatePicker(
                        L10n.text("Through"),
                        selection: $viewModel.dateThrough,
                        in: viewModel.dateFrom...,
                        displayedComponents: .date
                    )
                    .labelsHidden()
                }
            }
            .opacity(viewModel.isDateEnabled ? 1.0 : 0.72)

            HStack(spacing: 6) {
                datePresetChip(L10n.text("This year"), preset: .thisYear)
                datePresetChip(L10n.text("Last 30d"), preset: .last30Days)
                datePresetChip(L10n.text("Last year"), preset: .lastYear)
            }
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: MintTheme.cardCornerRadius, style: .continuous))
    }

    private func datePresetChip(_ title: String, preset: DateFilter.QuickPreset) -> some View {
        Button(title) {
            viewModel.applyDatePreset(preset)
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.glass)
        .controlSize(.small)
    }
}

private struct PlaceFilterCard: View {
    @Bindable var viewModel: AppViewModel
    @Bindable var placeSearch: PlaceSearchModel
    @FocusState.Binding var focusedField: AppFocusField?

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { PlaceFilter.sliderValue(forRadius: viewModel.placeRadiusMeters) },
            set: { newValue in
                viewModel.previewRadius(PlaceFilter.radius(forSliderValue: newValue))
                viewModel.finishMapEdit()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.text("Place"), systemImage: "mappin.and.ellipse")
                    .font(.headline)
                    .foregroundStyle(viewModel.isPlaceEnabled ? MintTheme.accent : .primary)
                Spacer()
                Toggle(L10n.text("Place"), isOn: $viewModel.isPlaceEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MintTheme.accent)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField(L10n.text("Search place or address…"), text: $placeSearch.query)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .focused($focusedField, equals: .sidebarPlaceSearch)
                        .onSubmit {
                            placeSearch.submitQuery { coord, label in
                                viewModel.selectSearchedPlace(coordinate: coord, label: label)
                            }
                        }
                    if placeSearch.isSearching {
                        ProgressView()
                            .controlSize(.mini)
                    } else if !placeSearch.query.isEmpty {
                        Button {
                            placeSearch.query = ""
                            placeSearch.clearSuggestions()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.text("Clear search"))
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                if let error = placeSearch.searchError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if !placeSearch.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(placeSearch.suggestions.prefix(4).enumerated()), id: \.offset) { index, suggestion in
                            Button {
                                focusedField = nil
                                placeSearch.selectCompletion(suggestion) { coord, label in
                                    viewModel.selectSearchedPlace(coordinate: coord, label: label)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(suggestion.title)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if index < min(placeSearch.suggestions.count, 4) - 1 {
                                Divider()
                            }
                        }
                    }
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }

            ZStack(alignment: .topTrailing) {
                PlaceMapSurface(
                    viewModel: viewModel,
                    coordinateSpaceName: "AlbumMintMiniMap",
                    isMiniMap: true
                )
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                )

                Button {
                    if !viewModel.isPlaceEnabled {
                        viewModel.isPlaceEnabled = true
                    }
                    viewModel.isMapExpanded.toggle()
                } label: {
                    Label(
                        viewModel.isMapExpanded ? L10n.text("Show Grid") : L10n.text("Expand Map"),
                        systemImage: viewModel.isMapExpanded ? "square.grid.2x2" : "arrow.up.left.and.arrow.down.right"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .padding(8)
            }

            HStack(spacing: 6) {
                ForEach(PlaceFilter.presetRadiiMeters, id: \.self) { meters in
                    let isSelected = abs(viewModel.placeRadiusMeters - meters) < 5
                    Button(MintFormatting.radiusLabel(meters: meters)) {
                        viewModel.applyPlaceRadiusPreset(meters)
                    }
                    .font(.caption.weight(.medium))
                    .buttonStyle(.glass)
                    .tint(isSelected ? MintTheme.accent : nil)
                    .controlSize(.small)
                }
                Spacer()
                Text(MintFormatting.radiusLabel(meters: viewModel.placeRadiusMeters))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Slider(value: sliderBinding, in: 0...1) { Text(L10n.text("Radius")) }
                .labelsHidden()
                .tint(MintTheme.accent)

            if viewModel.isPlaceEnabled && viewModel.missingGPSCount > 0 {
                Text(L10n.text("\(viewModel.missingGPSCount) items without GPS excluded"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: MintTheme.cardCornerRadius, style: .continuous))
    }
}

private struct TimeOfDayFilterCard: View {
    @Bindable var viewModel: AppViewModel

    private var fromDateBinding: Binding<Date> {
        Binding(
            get: { Self.date(forMinutes: viewModel.timeFromMinutes) },
            set: { newDate in
                viewModel.timeFromMinutes = Self.minutes(from: newDate)
            }
        )
    }

    private var throughDateBinding: Binding<Date> {
        Binding(
            get: { Self.date(forMinutes: viewModel.timeThroughMinutes) },
            set: { newDate in
                viewModel.timeThroughMinutes = Self.minutes(from: newDate)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.text("Time of day"), systemImage: "clock")
                    .font(.headline)
                    .foregroundStyle(viewModel.isTimeEnabled ? MintTheme.accent : .primary)
                Spacer()
                Toggle(L10n.text("Time of day"), isOn: $viewModel.isTimeEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MintTheme.accent)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("Start time"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DatePicker(
                        L10n.text("Start time"),
                        selection: fromDateBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                }

                Spacer()

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("End time"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DatePicker(
                        L10n.text("End time"),
                        selection: throughDateBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                }
            }
            .opacity(viewModel.isTimeEnabled ? 1.0 : 0.72)

            if viewModel.criteria.timeFilter.isOvernightWrap {
                Label(L10n.text("Overnight wrap (next day)"), systemImage: "moon.stars.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(MintTheme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(MintTheme.accent.opacity(0.14), in: Capsule())
            }
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: MintTheme.cardCornerRadius, style: .continuous))
    }

    private static func date(forMinutes totalMinutes: Int) -> Date {
        let clamped = min(max(totalMinutes, 0), 1439)
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = clamped / 60
        components.minute = clamped % 60
        components.second = 0
        return calendar.date(from: components) ?? Date()
    }

    private static func minutes(from date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}
