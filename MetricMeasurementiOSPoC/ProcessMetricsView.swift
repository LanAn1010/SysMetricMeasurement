import Darwin
import Foundation
import SwiftUI

struct ProcessMetricsView: View {
    let process: TraceProcess

    @State private var model: ProcessMetricsModel

    init(process: TraceProcess) {
        self.process = process
        _model = State(
            initialValue: ProcessMetricsModel(
                processIdentifier: process.pid,
                processUID: process.uid
            )
        )
    }

    var body: some View {
        List {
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
                retry: { Task { await model.load() } }
            )
            ForEach(model.sections) { section in
                ProcessMetricSamplesSection(section: section)
            }
        }
        .navigationTitle(process.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.load() }
                } label: {
                    Label("Refresh Metrics", systemImage: "arrow.clockwise")
                }
                .disabled(model.liveStatus == .loading)
            }
        }
        .refreshable {
            await model.load()
        }
        .task(id: process.uniquePID) {
            await model.load()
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
        Section("Process") {
            LabeledContent("PID", value: processIdentifier.formatted())
            LabeledContent("Unique PID", value: uniqueProcessIdentifier.formatted())
            if let parentProcessIdentifier {
                LabeledContent("Parent PID", value: parentProcessIdentifier.formatted())
            }
            if let uid {
                LabeledContent("UID", value: uid.formatted())
            }
            if let gid {
                LabeledContent("GID", value: gid.formatted())
            }
            if let startDate {
                LabeledContent("Started") {
                    Text(startDate, format: .dateTime.year().month().day().hour().minute().second())
                        .multilineTextAlignment(.trailing)
                }
            }
            if let executableUUID {
                LabeledContent("Executable UUID") {
                    Text(executableUUID.uuidString)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }
            if let executablePath {
                LabeledContent("Executable") {
                    Text(executablePath)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct ProcessSnapshotSection: View {
    let snapshot: TraceTaskSnapshot

    var body: some View {
        Section {
            ByteValueRow("Physical Footprint", bytes: snapshot.physicalFootprintBytes)
            ByteValueRow("Peak Resident Size", bytes: snapshot.maximumResidentBytes)
            LabeledContent("Faults", value: snapshot.faults.formatted())
            LabeledContent("Page-ins", value: snapshot.pageIns.formatted())
            LabeledContent("Copy-on-write Faults", value: snapshot.copyOnWriteFaults.formatted())
            LabeledContent("Suspend Count", value: snapshot.suspendCount.formatted())
            LabeledContent("Latency QoS") {
                Text(TraceQoS.title(for: UInt8(clamping: snapshot.latencyQoS)))
            }
            LabeledContent("Was Throttled") {
                BooleanValueText(value: snapshot.wasThrottled)
            }
            LabeledContent("Did Throttle") {
                BooleanValueText(value: snapshot.didThrottle)
            }
        } header: {
            Text("Stackshot Snapshot")
        } footer: {
            Text("These values were captured with the process list and do not require live process access.")
        }
    }
}

private struct ProcessIOSection: View {
    let statistics: TraceIOStatistics

    var body: some View {
        Section {
            CountAndBytesRow(title: "Disk Reads", count: statistics.diskReadsCount, bytes: statistics.diskReadsBytes)
            CountAndBytesRow(title: "Disk Writes", count: statistics.diskWritesCount, bytes: statistics.diskWritesBytes)
            CountAndBytesRow(title: "Paging I/O", count: statistics.pagingCount, bytes: statistics.pagingBytes)
            CountAndBytesRow(title: "Non-paging I/O", count: statistics.nonPagingCount, bytes: statistics.nonPagingBytes)
            CountAndBytesRow(title: "Data I/O", count: statistics.dataCount, bytes: statistics.dataBytes)
            CountAndBytesRow(title: "Metadata I/O", count: statistics.metadataCount, bytes: statistics.metadataBytes)
            ForEach(TraceIOPriority.allCases) { priority in
                CountAndBytesRow(
                    title: priority.title,
                    count: statistics.priorityCounts[priority.rawValue],
                    bytes: statistics.priorityBytes[priority.rawValue]
                )
            }
        } header: {
            Text("Stackshot I/O")
        } footer: {
            Text("Counters are cumulative for the lifetime of this process.")
        }
    }
}

private struct ProcessThreadSummarySection: View {
    let processName: String
    let summary: TraceThreadSummary
    let threads: [TraceThread]

    var body: some View {
        Section("Threads") {
            LabeledContent("Thread Count", value: summary.count.formatted())
            LabeledContent("User CPU Time") {
                MachTimeValueText(ticks: summary.totalUserTime)
            }
            LabeledContent("System CPU Time") {
                MachTimeValueText(ticks: summary.totalSystemTime)
            }
            LabeledContent("System Calls", value: summary.totalSystemCalls.formatted())
            if let minimum = summary.minimumBasePriority,
               let maximum = summary.maximumBasePriority {
                PriorityRangeRow(title: "Base Priority", minimum: minimum, maximum: maximum)
            }
            if let minimum = summary.minimumScheduledPriority,
               let maximum = summary.maximumScheduledPriority {
                PriorityRangeRow(title: "Scheduled Priority", minimum: minimum, maximum: maximum)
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
                LabeledContent("Thread Details", value: threads.count.formatted())
            }
        }
    }
}

private struct ProcessThreadsView: View {
    let processName: String
    let threads: [TraceThread]

    var body: some View {
        List(threads) { thread in
            ProcessThreadRow(thread: thread)
        }
        .navigationTitle("\(processName) Threads")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProcessThreadRow: View {
    let thread: TraceThread

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name = thread.name {
                Text(name)
                    .font(.headline)
            } else {
                Text("Thread \(thread.threadID)")
                    .font(.headline)
            }
            Text("ID \(thread.threadID)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack {
                if let state = thread.primaryState {
                    Text(state.title)
                }
                Text(TraceQoS.title(for: thread.effectiveQoS))
                Text("Priority \(thread.basePriority)/\(thread.scheduledPriority)")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if thread.waitEvent != 0 {
                Text("Wait Event \(thread.waitEventHex)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct LiveMetricAvailabilitySection: View {
    let status: LiveMetricStatus
    let retry: () -> Void

    var body: some View {
        Section("Live Metrics") {
            switch status {
            case .notRequested:
                Label("Not Requested", systemImage: "minus.circle")
                    .foregroundStyle(.secondary)
            case .loading:
                HStack {
                    ProgressView()
                    Text("Fetching Metrics")
                }
            case .available:
                Label("Available", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .unavailable(let reason):
                Label("Unavailable", systemImage: "lock.circle")
                    .foregroundStyle(.orange)
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Try Again", action: retry)
            }
        }
    }
}

private struct ProcessMetricSamplesSection: View {
    let section: ProcessMetricSection

    var body: some View {
        Section {
            if section.samples.isEmpty {
                Text("No samples returned")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(section.samples) { sample in
                    ProcessMetricSampleRow(
                        name: sample.displayName,
                        value: sample.formattedValue,
                        isCumulative: sample.isCumulative
                    )
                }
            }
        } header: {
            Text(section.kind.title)
        } footer: {
            if section.kind.usesCumulativeCounters {
                Text("Counters are cumulative. Refresh to observe changes.")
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
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .monospacedDigit()
                if isCumulative {
                    Text("Cumulative")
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
            VStack(alignment: .trailing, spacing: 2) {
                Text(Int64(clamping: bytes), format: .byteCount(style: .memory))
                    .monospacedDigit()
                Text("\(count, format: .number) operations")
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
            Text("Yes")
        } else {
            Text("No")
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
    private let processIdentifier: Int32
    private let processUID: UInt32?

    private(set) var sections: [ProcessMetricSection] = []
    private(set) var liveStatus = LiveMetricStatus.notRequested

    init(processIdentifier: Int32, processUID: UInt32?) {
        self.processIdentifier = processIdentifier
        self.processUID = processUID
    }

    func load() async {
        guard liveStatus != .loading else { return }
        sections = []
        liveStatus = .loading

        do {
            sections = try await ProcessMetricClient.fetch(processIdentifier: processIdentifier)
            liveStatus = .available
        } catch {
            liveStatus = .unavailable(reason(for: error))
        }
    }

    private func reason(for error: Error) -> String {
        let applicationUID = UInt32(getuid())
        if let processUID, processUID != applicationUID {
            return String(
                localized: "Protected process (UID \(processUID)). Live metrics are unavailable from app UID \(applicationUID)."
            )
        }
        return error.localizedDescription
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
            ) + " s"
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
        case .memory: "Memory"
        case .disk: "Disk I/O"
        case .network: "Network"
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
        case .priority0: "Priority 0 I/O"
        case .priority1: "Priority 1 I/O"
        case .priority2: "Priority 2 I/O"
        case .priority3: "Priority 3 I/O"
        }
    }
}

private enum TraceQoS {
    static func title(for value: UInt8) -> LocalizedStringResource {
        switch value {
        case 1: "Maintenance"
        case 2: "Background"
        case 3: "Utility"
        case 4: "Legacy"
        case 5: "User Initiated"
        case 6: "User Interactive"
        default: "Unspecified"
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
        case .waiting: "Waiting"
        case .suspended: "Suspended"
        case .running: "Running"
        case .uninterruptible: "Uninterruptible"
        case .terminating: "Terminating"
        case .idle: "Idle"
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
            "MetricMeasurement returned malformed metric data."
        }
    }
}
