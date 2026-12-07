import Darwin
import Foundation
import SwiftUI

struct ProcessMetricsView: View {
    let traceController: TraceController

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: ProcessMetricsModel

    init(process: TraceProcess, capturedAt: Date?, traceController: TraceController) {
        self.traceController = traceController
        _model = State(
            initialValue: ProcessMetricsModel(
                process: process,
                capturedAt: capturedAt
            )
        )
    }

    var body: some View {
        let process = model.process

        GeometryReader { geometry in
            let usesColumns = !dynamicTypeSize.isAccessibilitySize && geometry.size.width >= 300

            VStack(spacing: 0) {
                if let issue = model.snapshotIssue {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TraceTablePalette.chrome)
                        .overlay(alignment: .bottom) { TraceTableRule() }
                }

                if usesColumns {
                    MetricTableColumns {
                        Text("字段")
                    } value: {
                        Text("值")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.vertical, 8)
                    .background(TraceTablePalette.chrome)
                    .overlay(alignment: .bottom) { TraceTableRule() }
                    .accessibilityHidden(true)
                }

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ProcessIdentitySection(
                            processIdentifier: process.pid,
                            uniqueProcessIdentifier: process.uniquePID,
                            parentProcessIdentifier: process.parentPID,
                            uid: process.uid,
                            gid: process.gid,
                            executablePath: process.executablePath,
                            executableUUID: process.executableUUID,
                            startDate: process.snapshot.startDate
                        )
                        ProcessSnapshotSection(snapshot: process.snapshot)
                        if let ioStatistics = process.ioStatistics {
                            ProcessIOSection(statistics: ioStatistics)
                        }
                        ProcessThreadSummarySection(
                            processName: process.name,
                            summary: process.threadSummary,
                            threads: process.threads
                        )
                        LiveMetricAvailabilitySection(
                            status: model.liveStatus,
                            sampledAt: model.liveSampledAt,
                            retry: { Task { await refresh() } }
                        )
                        ForEach(model.sections) { section in
                            ProcessMetricSamplesSection(section: section)
                        }
                    }
                    .labeledContentStyle(MetricTableLabeledContentStyle())
                }
                .refreshable {
                    await refresh()
                }
            }
            .environment(\.metricColumnWidth, usesColumns ? geometry.size.width * 0.44 : nil)
        }
        .background(TraceTablePalette.surface)
        .navigationTitle(process.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TraceTablePalette.surface, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(process.name)
                        .font(.headline)
                        .lineLimit(1)
                    if let capturedAt = model.capturedAt {
                        Text("快照 \(capturedAt, format: .dateTime.hour().minute().second())")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if model.isRefreshingSnapshot {
                    ProgressView()
                        .accessibilityLabel("正在刷新快照")
                } else {
                    Button("刷新指标", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                }
            }
        }
        .task(id: process.uniquePID) {
            await model.loadLiveMetrics()
        }
    }

    private func refresh() async {
        if await model.refreshSnapshot(using: traceController.capture) {
            await model.loadLiveMetrics()
        }
    }
}

private extension EnvironmentValues {
    @Entry var metricColumnWidth: CGFloat? = nil
}

private struct MetricTableColumns<Label: View, Value: View>: View {
    @Environment(\.metricColumnWidth) private var labelWidth
    @ViewBuilder let label: Label
    @ViewBuilder let value: Value

    var body: some View {
        if let labelWidth {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                label
                    .padding(.horizontal, 12)
                    .frame(width: labelWidth, alignment: .leading)
                value
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay(alignment: .leading) {
                TraceTableRule(axis: .vertical)
                    .padding(.leading, labelWidth)
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                label
                value
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MetricTableLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        MetricTableColumns {
            configuration.label
                .foregroundStyle(.secondary)
        } value: {
            configuration.content
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct MetricTableSection<Content: View>: View {
    let title: LocalizedStringResource
    let note: LocalizedStringResource?
    let content: Content

    init(
        _ title: LocalizedStringResource,
        note: LocalizedStringResource? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TraceTablePalette.chrome)
                .overlay(alignment: .bottom) { TraceTableRule() }
                .accessibilityAddTraits(.isHeader)

            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, row in
                    row
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TraceTablePalette.row(at: index))
                        .overlay(alignment: .bottom) { TraceTableRule() }
                }
            }

            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct ProcessIdentitySection: View {
    let processIdentifier: Int32
    let uniqueProcessIdentifier: UInt64
    let parentProcessIdentifier: Int32?
    let uid: UInt32?
    let gid: UInt32?
    let executablePath: String?
    let executableUUID: UUID?
    let startDate: Date?

    var body: some View {
        MetricTableSection("进程") {
            if let executablePath {
                LabeledContent("可执行文件") {
                    Text(executablePath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            LabeledContent("进程 ID", value: processIdentifier.formatted(.number.grouping(.never)))
            LabeledContent("唯一 PID", value: uniqueProcessIdentifier.formatted(.number.grouping(.never)))
            if let parentProcessIdentifier {
                LabeledContent("父进程 PID", value: parentProcessIdentifier.formatted(.number.grouping(.never)))
            }
            if let uid {
                LabeledContent("UID", value: uid.formatted(.number.grouping(.never)))
            }
            if let gid {
                LabeledContent("GID", value: gid.formatted(.number.grouping(.never)))
            }
            if let startDate {
                LabeledContent("启动时间") {
                    Text(startDate, format: .dateTime.year().month().day().hour().minute().second())
                }
            }
            if let executableUUID {
                LabeledContent("可执行文件 UUID") {
                    Text(executableUUID.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct ProcessSnapshotSection: View {
    let snapshot: TraceTaskSnapshot

    var body: some View {
        MetricTableSection("堆栈快照") {
            ByteValueRow("物理内存占用", bytes: snapshot.physicalFootprintBytes)
            ByteValueRow("峰值常驻内存", bytes: snapshot.maximumResidentBytes)
            LabeledContent("缺页次数", value: snapshot.faults.formatted())
            LabeledContent("页面换入", value: snapshot.pageIns.formatted())
            LabeledContent("写时复制缺页", value: snapshot.copyOnWriteFaults.formatted())
            LabeledContent("挂起次数", value: snapshot.suspendCount.formatted())
            LabeledContent("延迟 QoS") {
                Text(TraceQoS.title(for: UInt8(clamping: snapshot.latencyQoS)))
            }
            LabeledContent("是否被限流") {
                BooleanValueText(value: snapshot.wasThrottled)
            }
            LabeledContent("是否限流") {
                BooleanValueText(value: snapshot.didThrottle)
            }
        }
    }
}

private struct ProcessIOSection: View {
    let statistics: TraceIOStatistics

    var body: some View {
        MetricTableSection("堆栈快照 I/O", note: "计数器为该进程生命周期内的累计值。") {
            CountAndBytesRow(title: "磁盘读取", count: statistics.diskReadsCount, bytes: statistics.diskReadsBytes)
            CountAndBytesRow(title: "磁盘写入", count: statistics.diskWritesCount, bytes: statistics.diskWritesBytes)
            CountAndBytesRow(title: "分页 I/O", count: statistics.pagingCount, bytes: statistics.pagingBytes)
            CountAndBytesRow(title: "非分页 I/O", count: statistics.nonPagingCount, bytes: statistics.nonPagingBytes)
            CountAndBytesRow(title: "数据 I/O", count: statistics.dataCount, bytes: statistics.dataBytes)
            CountAndBytesRow(title: "元数据 I/O", count: statistics.metadataCount, bytes: statistics.metadataBytes)
            ForEach(TraceIOPriority.allCases) { priority in
                CountAndBytesRow(
                    title: priority.title,
                    count: statistics.priorityCounts[priority.rawValue],
                    bytes: statistics.priorityBytes[priority.rawValue]
                )
            }
        }
    }
}

private struct ProcessThreadSummarySection: View {
    let processName: String
    let summary: TraceThreadSummary
    let threads: [TraceThread]

    var body: some View {
        MetricTableSection("线程") {
            LabeledContent("线程数", value: summary.count.formatted())
            LabeledContent("用户 CPU 时间") {
                MachTimeValueText(ticks: summary.totalUserTime)
            }
            LabeledContent("系统 CPU 时间") {
                MachTimeValueText(ticks: summary.totalSystemTime)
            }
            LabeledContent("系统调用", value: summary.totalSystemCalls.formatted())
            if let minimum = summary.minimumBasePriority,
               let maximum = summary.maximumBasePriority {
                PriorityRangeRow(title: "基础优先级", minimum: minimum, maximum: maximum)
            }
            if let minimum = summary.minimumScheduledPriority,
               let maximum = summary.maximumScheduledPriority {
                PriorityRangeRow(title: "调度优先级", minimum: minimum, maximum: maximum)
            }
            ForEach(summary.stateCounts) { stateCount in
                LabeledContent {
                    Text(stateCount.count, format: .number)
                } label: {
                    Text(stateCount.state.title)
                }
            }
            ForEach(summary.qosCounts) { qosCount in
                LabeledContent {
                    Text(qosCount.count, format: .number)
                } label: {
                    Text(TraceQoS.title(for: qosCount.qos))
                }
            }
            NavigationLink {
                ProcessThreadsView(processName: processName, threads: threads)
            } label: {
                LabeledContent {
                    HStack {
                        Text(threads.count, format: .number)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                } label: {
                    Text("线程详情")
                        .foregroundStyle(Color.accentColor)
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(TraceTableButtonStyle())
        }
    }
}

private struct ProcessThreadsView: View {
    let processName: String
    let threads: [TraceThread]

    var body: some View {
        Group {
            if threads.isEmpty {
                ContentUnavailableView("跟踪中没有线程", systemImage: "list.bullet")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(threads.enumerated()), id: \.element.id) { index, thread in
                            ProcessThreadRow(thread: thread)
                                .background(TraceTablePalette.row(at: index))
                                .overlay(alignment: .bottom) { TraceTableRule() }
                        }
                    }
                }
            }
        }
        .background(TraceTablePalette.surface)
        .navigationTitle("\(processName) 线程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TraceTablePalette.surface, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
    }
}

private struct ProcessThreadRow: View {
    let thread: TraceThread

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let name = thread.name {
                Text(name)
                    .font(.subheadline.weight(.medium))
                Text("ID \(thread.threadID, format: .number.grouping(.never))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("线程 \(thread.threadID, format: .number.grouping(.never))")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .textSelection(.enabled)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    threadStatus
                }
                VStack(alignment: .leading, spacing: 2) {
                    threadStatus
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if thread.waitEvent != 0 {
                Text("等待事件 \(thread.waitEventHex)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var threadStatus: some View {
        if let state = thread.primaryState {
            Text(state.title)
        }
        Text(TraceQoS.title(for: thread.effectiveQoS))
        Text("优先级 \(thread.basePriority)/\(thread.scheduledPriority)")
    }
}

private struct LiveMetricAvailabilitySection: View {
    let status: LiveMetricStatus
    let sampledAt: Date?
    let retry: () -> Void

    var body: some View {
        MetricTableSection("实时指标") {
            LabeledContent("状态") {
                statusLabel
            }
            if let sampledAt {
                LabeledContent("上次采样") {
                    Text(sampledAt, format: .dateTime.hour().minute().second())
                }
            }
            if case .unavailable(let reason) = status {
                LabeledContent("详情", value: reason)
                Button("重试", action: retry)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch status {
        case .notRequested:
            Label("未请求", systemImage: "minus.circle")
                .foregroundStyle(.secondary)
        case .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("正在获取指标")
            }
        case .available:
            Label("可用", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
        case .unavailable:
            Label("不可用", systemImage: "lock.circle")
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProcessMetricSamplesSection: View {
    let section: ProcessMetricSection

    var body: some View {
        MetricTableSection(
            section.kind.title,
            note: section.kind.usesCumulativeCounters ? "计数器为累计值，刷新以查看变化。" : nil
        ) {
            if section.samples.isEmpty {
                Text("未返回采样数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            } else {
                ForEach(section.samples) { sample in
                    ProcessMetricSampleRow(
                        name: sample.displayName,
                        value: sample.formattedValue,
                        isCumulative: sample.isCumulative
                    )
                }
            }
        }
    }
}

private struct ProcessMetricSampleRow: View {
    let name: String
    let value: String
    let isCumulative: Bool

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .textSelection(.enabled)
                if isCumulative {
                    Text("累计")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } label: {
            Text(name)
        }
    }
}

private struct ByteValueRow: View {
    let title: LocalizedStringResource
    let bytes: UInt64

    init(_ title: LocalizedStringResource, bytes: UInt64) {
        self.title = title
        self.bytes = bytes
    }

    var body: some View {
        LabeledContent {
            Text(Int64(clamping: bytes), format: .byteCount(style: .memory))
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }
}

private struct CountAndBytesRow: View {
    let title: LocalizedStringResource
    let count: UInt64
    let bytes: UInt64

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 2) {
                Text(Int64(clamping: bytes), format: .byteCount(style: .memory))
                    .monospacedDigit()
                Text("\(count, format: .number) 次操作")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
        }
    }
}

private struct PriorityRangeRow: View {
    let title: LocalizedStringResource
    let minimum: Int16
    let maximum: Int16

    var body: some View {
        LabeledContent {
            if minimum == maximum {
                Text(minimum, format: .number)
            } else {
                Text("\(minimum, format: .number)–\(maximum, format: .number)")
            }
        } label: {
            Text(title)
        }
    }
}

private struct BooleanValueText: View {
    let value: Bool

    var body: some View {
        if value {
            Text("是")
        } else {
            Text("否")
        }
    }
}

private struct MachTimeValueText: View {
    let ticks: UInt64

    var body: some View {
        Text("\(TraceMachTime.seconds(ticks), format: .number.precision(.fractionLength(0...3))) seconds")
            .monospacedDigit()
    }
}

@MainActor
@Observable
private final class ProcessMetricsModel {
    private(set) var process: TraceProcess
    private(set) var capturedAt: Date?
    private(set) var snapshotIssue: String?
    private(set) var isRefreshingSnapshot = false
    private(set) var sections: [ProcessMetricSection] = []
    private(set) var liveStatus = LiveMetricStatus.notRequested
    private(set) var liveSampledAt: Date?

    init(process: TraceProcess, capturedAt: Date?) {
        self.process = process
        self.capturedAt = capturedAt
    }

    func refreshSnapshot(using capture: @MainActor () async throws -> CapturedTrace) async -> Bool {
        guard !isRefreshingSnapshot else { return false }
        isRefreshingSnapshot = true
        snapshotIssue = nil
        defer { isRefreshingSnapshot = false }

        do {
            let trace = try await capture()
            try Task.checkCancellation()
            guard let updatedProcess = trace.processes.first(where: {
                $0.uniquePID == process.uniquePID && $0.pid == process.pid
            }) else {
                snapshotIssue = String(localized: "最新一次捕获未包含此进程，显示上一次快照。")
                return false
            }
            process = updatedProcess
            capturedAt = trace.capturedAt
            return true
        } catch is CancellationError {
            return false
        } catch {
            snapshotIssue = error.localizedDescription
            return false
        }
    }

    func loadLiveMetrics() async {
        guard liveStatus != .loading else { return }
        let previousStatus = liveStatus
        liveStatus = .loading

        do {
            let samples = try await ProcessMetricClient.fetch(processIdentifier: process.pid)
            try Task.checkCancellation()
            sections = samples
            liveSampledAt = .now
            liveStatus = .available
        } catch is CancellationError {
            liveStatus = previousStatus
        } catch {
            liveStatus = Task.isCancelled ? previousStatus : .unavailable(error.localizedDescription)
        }
    }
}

private enum LiveMetricStatus: Equatable {
    case notRequested
    case loading
    case available
    case unavailable(String)
}

private struct ProcessMetricSection: Identifiable, Equatable, Sendable {
    let kind: ProcessMetricKind
    let samples: [ProcessMetricSample]

    var id: ProcessMetricKind { kind }
}

private struct ProcessMetricSample: Identifiable, Equatable, Sendable {
    let tag: String
    let value: Double
    let unit: String

    var id: String { tag }

    var displayName: String {
        tag
            .replacingOccurrences(of: "utilization.", with: "")
            .split(separator: ".")
            .map { component in
                switch component {
                case "cpu": "CPU"
                case "io": "I/O"
                case "qos": "QoS"
                default: component.capitalized
                }
            }
            .joined(separator: " · ")
    }

    var isCumulative: Bool {
        tag.hasPrefix("utilization.cpu.") || tag.hasPrefix("utilization.io.")
    }

    var formattedValue: String {
        switch unit {
        case "byte":
            return Int64(value).formatted(.byteCount(style: .memory))
        case "ns":
            return (value / 1_000_000_000).formatted(
                .number.precision(.fractionLength(0...3))
            ) + " 秒"
        default:
            let formatted = value.formatted(
                .number.notation(.compactName).precision(.significantDigits(3))
            )
            return unit.isEmpty ? formatted : "\(formatted) \(unit)"
        }
    }
}

private enum ProcessMetricKind: String, Identifiable, Equatable, Sendable {
    case cpu
    case memory
    case disk
    case network

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .cpu: "CPU"
        case .memory: "内存"
        case .disk: "磁盘 I/O"
        case .network: "网络"
        }
    }

    var usesCumulativeCounters: Bool {
        switch self {
        case .cpu, .disk, .network: true
        case .memory: false
        }
    }
}

private enum TraceIOPriority: Int, CaseIterable, Identifiable {
    case priority0
    case priority1
    case priority2
    case priority3

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .priority0: "优先级 0 I/O"
        case .priority1: "优先级 1 I/O"
        case .priority2: "优先级 2 I/O"
        case .priority3: "优先级 3 I/O"
        }
    }
}

private enum TraceQoS {
    static func title(for value: UInt8) -> LocalizedStringResource {
        switch value {
        case 1: "维护"
        case 2: "后台"
        case 3: "实用工具"
        case 4: "旧版"
        case 5: "用户发起"
        case 6: "用户交互"
        default: "未指定"
        }
    }
}

private enum TraceMachTime {
    private static let timebase: mach_timebase_info_data_t = {
        var value = mach_timebase_info_data_t()
        mach_timebase_info(&value)
        return value
    }()

    static func seconds(_ ticks: UInt64) -> Double {
        guard timebase.denom != 0 else { return 0 }
        let nanoseconds = Double(ticks) * Double(timebase.numer) / Double(timebase.denom)
        return nanoseconds / 1_000_000_000
    }
}

private extension TraceThreadState {
    var title: LocalizedStringResource {
        switch self {
        case .waiting: "等待中"
        case .suspended: "已挂起"
        case .running: "运行中"
        case .uninterruptible: "不可中断"
        case .terminating: "正在终止"
        case .idle: "空闲"
        }
    }
}

private extension TraceThread {
    var primaryState: TraceThreadState? {
        TraceThreadState.allCases.first { (state & $0.rawValue) != 0 }
    }

    var waitEventHex: String {
        String(format: "0x%016llX", waitEvent)
    }
}

private enum ProcessMetricClient {
    static func fetch(processIdentifier: Int32) async throws -> [ProcessMetricSection] {
        try await withCheckedThrowingContinuation { continuation in
            ProcessMetricSampler.fetch(forProcessIdentifier: processIdentifier) { sections, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                do {
                    continuation.resume(returning: try decode(sections ?? []))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func decode(_ rawSections: [[String: Any]]) throws -> [ProcessMetricSection] {
        try rawSections.map { rawSection in
            guard
                let identifier = rawSection["identifier"] as? String,
                let kind = ProcessMetricKind(rawValue: identifier),
                let rawSamples = rawSection["samples"] as? [[String: Any]]
            else {
                throw DecodeError.invalidSection
            }

            let samples = try rawSamples.map { rawSample in
                guard
                    let tag = rawSample["tag"] as? String,
                    let value = rawSample["value"] as? NSNumber,
                    let unit = rawSample["unit"] as? String
                else {
                    throw DecodeError.invalidSample
                }
                return ProcessMetricSample(tag: tag, value: value.doubleValue, unit: unit)
            }
            return ProcessMetricSection(kind: kind, samples: samples)
        }
    }

    private enum DecodeError: LocalizedError {
        case invalidSection
        case invalidSample

        var errorDescription: String? {
            "MetricMeasurement 返回了格式错误的指标数据。"
        }
    }
}
