import SwiftUI
import Charts
import AppKit

struct ResultHeights {
    var viewport: CGFloat = 800
    var chart: CGFloat { min(max(viewport * 0.4, 200), 420) }
    var empty: CGFloat { min(max(viewport * 0.25, 140), 200) }
}
private struct ResultHeightsKey: EnvironmentKey { static let defaultValue = ResultHeights() }
extension EnvironmentValues {
    var resultHeights: ResultHeights {
        get { self[ResultHeightsKey.self] }
        set { self[ResultHeightsKey.self] = newValue }
    }
}

struct QueryCard: View {
    let query: SavedQuery
    let state: CardState
    let window: QueryWindow
    let datasource: String
    @Binding var isExpanded: Bool
    let run: () -> Void
    let edit: () -> Void
    let duplicate: () -> Void
    let up: () -> Void
    let down: () -> Void
    let delete: () -> Void
    @State private var showingNotes = false
    @Environment(\.resultHeights) private var heights

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).frame(width: 14)
                    .draggable(query.id.uuidString) { Text(query.title).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)) }
                    .help("Drag to reorder").accessibilityHidden(true)
                Button {
                    withAnimation(.snappy(duration: 0.2)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.body.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(query.title).font(.title3.weight(.semibold)).lineLimit(1)
                            Text("\(query.language.rawValue) · \(datasource)")
                                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Collapse query results" : "Expand query results")
                .accessibilityLabel(query.title)
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityHint("Show or hide query results")
                Spacer()
                if !isExpanded, let error = state.error {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).help(error)
                        .accessibilityLabel("Query error: \(error)")
                }
                if state.loading { ProgressView().controlSize(.small) }
                if state.stale { Label("Stale", systemImage: "clock.badge.exclamationmark").font(.callout.weight(.medium)).foregroundStyle(.orange).padding(.horizontal, 8).padding(.vertical, 3).background(.orange.opacity(0.12), in: Capsule()) }
                Button(action: run) { Label("Run", systemImage: "play.fill").labelStyle(.iconOnly) }.disabled(state.loading).help("Run query")
                Button(action: edit) { Label("Edit", systemImage: "pencil").labelStyle(.iconOnly) }.help("Edit query")
                Button { showingNotes.toggle() } label: {
                    Label("Query notes", systemImage: "info.circle").labelStyle(.iconOnly)
                }
                .help("Show query notes")
                .popover(isPresented: $showingNotes, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Query notes").font(.headline)
                        ScrollView {
                            Text(query.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "Add context, expected values, or tips for interpreting this query’s results."
                                 : query.notes)
                                .font(.body).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(maxHeight: 260)
                        Button("Edit Notes…") { showingNotes = false; edit() }
                    }.padding(20).frame(width: 360)
                }
                Menu {
                    Button("Copy Query", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(query.text, forType: .string)
                    }
                    Divider()
                    Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
                    Button("Move Up", systemImage: "arrow.up", action: up); Button("Move Down", systemImage: "arrow.down", action: down)
                    Divider(); Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Query actions").help("Copy, duplicate, reorder, or delete query")
            }.buttonStyle(.borderless).labelStyle(.titleAndIcon)
            if isExpanded {
                if let error = state.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }
                if let result = state.result {
                    if result.isEmpty { ContentUnavailableView("No results", systemImage: "tray", description: Text("The query returned no valid samples in this time range.")).frame(maxWidth: .infinity).frame(height: heights.empty) }
                    else if query.kind == .logs { LogResults(entries: result.logs) }
                    else { MetricChart(series: result.series, window: window, step: result.window.step, unit: query.unit, height: heights.chart) }
                    ForEach(result.warnings, id: \.self) { Text($0).font(.callout).foregroundStyle(.orange) }
                    if query.kind == .logs { Text("Limit: 1,000 entries\(result.possiblyTruncated ? " · Limit reached. More entries may exist." : "")").font(.callout).foregroundStyle(result.possiblyTruncated ? .orange : .secondary) }
                } else {
                    ContentUnavailableView(state.loading ? "Running query…" : "Ready to run", systemImage: "chart.xyaxis.line", description: Text("Use Run or Refresh All to fetch results.")).frame(maxWidth: .infinity).frame(height: heights.empty)
                }
                if let last = state.lastSuccess {
                    Text("Updated \(last.formatted(date: .omitted, time: .standard))")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator))
    }
}
struct MetricChart: View {
    let series: [TimeSeries]
    let window: QueryWindow
    let step: Int
    let unit: String
    let height: CGFloat
    @State private var hoveredDate: Date?
    @State private var pinnedDate: Date?
    @State private var cursorOnLeft = true
    @State private var showingAllSeries = false
    private static let legendLimit = 12
    private var selectedDate: Date? { pinnedDate ?? hoveredDate }
    private func color(_ id: String) -> Color {
        let hash = id.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .yellow, .indigo, .red, .mint]
        return palette[Int(hash % UInt64(palette.count))]
    }
    var body: some View {
        let legend = SeriesLegend(series)
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(series) { line in
                    ForEach(line.validSamples) { sample in
                        LineMark(x: .value("Time", sample.timestamp), y: .value("Value", sample.value!), series: .value("Series", line.id))
                            .interpolationMethod(.monotone).foregroundStyle(color(line.id)).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        if line.validSamples.count == 1 { PointMark(x: .value("Time", sample.timestamp), y: .value("Value", sample.value!)).foregroundStyle(color(line.id)) }
                    }
                }
                if let selectedDate { RuleMark(x: .value("Selected", selectedDate)).foregroundStyle(.secondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            }
            .frame(height: height)
            .chartXScale(domain: window.start...max(window.end, window.start.addingTimeInterval(1)))
            .chartYAxisLabel(unit)
            .chartYAxis { AxisMarks { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(.quaternary); AxisValueLabel().font(.callout).foregroundStyle(.secondary) } }
            .chartXAxis { AxisMarks { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.quaternary.opacity(0.5)); AxisValueLabel(format: .dateTime.hour().minute()).font(.callout).foregroundStyle(.secondary) } }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let date = { (location: CGPoint) -> Date? in
                        guard let frame = proxy.plotFrame else { return nil }
                        return proxy.value(atX: location.x - geometry[frame].origin.x)
                    }
                    ZStack(alignment: cursorOnLeft ? .topTrailing : .topLeading) {
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    hoveredDate = date(location)
                                    if pinnedDate == nil { cursorOnLeft = location.x < geometry.size.width / 2 }
                                case .ended: hoveredDate = nil
                                }
                            }
                            .onTapGesture { location in
                                cursorOnLeft = location.x < geometry.size.width / 2
                                pinnedDate = pinnedDate == nil ? date(location) : nil
                            }
                        if let selectedDate {
                            SampleFlyover(rows: rows(at: selectedDate, legend: legend), unit: unit, pinned: pinnedDate != nil, close: { pinnedDate = nil })
                                .frame(width: min(440, geometry.size.width * 0.48))
                                .frame(maxHeight: geometry.size.height, alignment: .top)
                                .allowsHitTesting(pinnedDate != nil)
                        }
                    }
                }
            }
            if !legend.common.isEmpty {
                Text("All series: \(legend.common)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .lineLimit(showingAllSeries ? nil : 2).help(legend.common)
            }
            FlowLayout(spacing: 14, lineSpacing: 4) {
                ForEach(showingAllSeries ? series : Array(series.prefix(Self.legendLimit))) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Circle().fill(color(line.id)).frame(width: 8, height: 8)
                        Text(legend.name(for: line)).fixedSize(horizontal: false, vertical: true)
                    }.help(line.label)
                }
            }.font(.callout).foregroundStyle(.secondary)
            if series.count > Self.legendLimit {
                Button(showingAllSeries ? "Show fewer series" : "Show all \(series.count) series") { showingAllSeries.toggle() }.buttonStyle(.link).font(.callout)
            }
            Text("Smoothed curve · Missing intervals connected · Hover for recorded samples, click to pin them").font(.callout).foregroundStyle(.tertiary)
        }
        .onChange(of: window) { if let pinnedDate, pinnedDate < window.start || pinnedDate > window.end { self.pinnedDate = nil } }
        .accessibilityLabel("Smoothed time series chart. Missing samples are connected. \(series.count) series.")
    }
    private func rows(at date: Date, legend: SeriesLegend) -> [SampleFlyover.Row] {
        series.compactMap { line in
            guard let sample = line.validSamples.min(by: { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }), let value = sample.value else { return nil }
            return SampleFlyover.Row(id: line.id, name: legend.name(for: line), color: color(line.id), value: value, timestamp: sample.timestamp, bridged: line.isBridged(at: date, step: step))
        }.sorted { $0.value > $1.value }
    }
}
struct SampleFlyover: View {
    struct Row: Identifiable { let id: String; let name: String; let color: Color; let value: Double; let timestamp: Date; let bridged: Bool }
    let rows: [Row]
    let unit: String
    let pinned: Bool
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recorded samples").font(.headline)
                Spacer()
                if pinned { Button(action: close) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Unpin samples").accessibilityLabel("Unpin samples") }
            }
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
            if !pinned { Text("Click to pin, scroll, and copy").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
        .shadow(radius: 8, y: 2)
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(row.color).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).foregroundStyle(.secondary)
                        Text("\(Text("\(row.value.formatted()) \(unit)").fontWeight(.semibold)) at \(row.timestamp.formatted(date: .omitted, time: .standard))").monospacedDigit()
                        if row.bridged { Text("Cursor is over a bridged missing interval").font(.caption).foregroundStyle(.secondary) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.font(.callout).textSelection(.enabled)
    }
}
/// Places items left to right and wraps to a new line when the width runs out.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0 && x + size.width > width { x = 0; y += lineHeight + lineSpacing; lineHeight = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width); lineHeight = max(lineHeight, size.height); x += size.width + spacing
        }
        return (frames, CGSize(width: widest, height: y + lineHeight))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}
struct LogResults: View {
    let entries: [LogEntry]
    private func tint(_ text: String) -> Color {
        let lower = text.lowercased()
        if lower.contains("error") || lower.contains("fatal") || lower.contains("level=err") { return .red }
        if lower.contains("warn") { return .orange }
        return .primary
    }
    @State private var expanded: Set<String> = []
    @State private var visible = 100
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(entries.prefix(visible)) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        Button { if expanded.contains(entry.id) { expanded.remove(entry.id) } else { expanded.insert(entry.id) } } label: { Image(systemName: expanded.contains(entry.id) ? "chevron.down" : "chevron.right") }.buttonStyle(.plain).accessibilityLabel(expanded.contains(entry.id) ? "Collapse log details" : "Expand log details").help(expanded.contains(entry.id) ? "Collapse log details" : "Show full message and labels")
                        Text(entry.timestamp.formatted(date: .omitted, time: .standard)).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
                        Text(entry.text).foregroundStyle(tint(entry.text)).lineLimit(expanded.contains(entry.id) ? nil : 2).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }
                    if expanded.contains(entry.id) {
                        Text("Timestamp (ns): \(entry.sourceTimestamp)\n" + entry.labels.keys.sorted().map { "\($0)=\(entry.labels[$0]!)" }.joined(separator: "\n")).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }.font(.system(.body, design: .monospaced)).padding(.vertical, 5)
                Divider()
            }
            if entries.count > visible {
                Button("Show \(min(100, entries.count - visible)) more of \(entries.count - visible) remaining") { visible += 100 }.padding(.top, 8)
            }
        }
    }
}
