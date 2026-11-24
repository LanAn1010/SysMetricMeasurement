import Foundation
import SwiftUI

struct ProcessMetricsView: View {
    let processName: String
    let processIdentifier: Int32
    let executablePath: String?

    @State private var model: ProcessMetricsModel

    init(processName: String, processIdentifier: Int32, executablePath: String?) {
        self.processName = processName
        self.processIdentifier = processIdentifier
        self.executablePath = executablePath
        _model = State(initialValue: ProcessMetricsModel(processIdentifier: processIdentifier))
    }

    var body: some View {
        List {
            ProcessIdentitySection(
                processIdentifier: processIdentifier,
                executablePath: executablePath
            )

            ForEach(model.sections) { section in
                ProcessMetricSamplesSection(section: section)
            }
        }
        .navigationTitle(processName)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.isLoading && model.sections.isEmpty {
                ProgressView("Fetching Metrics")
            } else if let errorMessage = model.errorMessage, model.sections.isEmpty {
                ContentUnavailableView {
                    Label("Metrics Unavailable", systemImage: "chart.xyaxis.line")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") {
                        Task { await model.load() }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.load() }
                } label: {
                    Label("Refresh Metrics", systemImage: "arrow.clockwise")
                }
                .disabled(model.isLoading)
            }
        }
        .refreshable {
            await model.load()
        }
        .task(id: processIdentifier) {
            await model.load()
        }
    }
}

private struct ProcessIdentitySection: View {
    let processIdentifier: Int32
    let executablePath: String?

    var body: some View {
        Section("Process") {
            LabeledContent("PID", value: processIdentifier.formatted())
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

@MainActor
@Observable
private final class ProcessMetricsModel {
    private let processIdentifier: Int32

    private(set) var sections: [ProcessMetricSection] = []
    private(set) var errorMessage: String?
    private(set) var isLoading = false

    init(processIdentifier: Int32) {
        self.processIdentifier = processIdentifier
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            sections = try await ProcessMetricClient.fetch(
                processIdentifier: processIdentifier
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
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

    private static func decode(
        _ rawSections: [[String: Any]]
    ) throws -> [ProcessMetricSection] {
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
                return ProcessMetricSample(
                    tag: tag,
                    value: value.doubleValue,
                    unit: unit
                )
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
