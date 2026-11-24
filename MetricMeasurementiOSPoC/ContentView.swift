import SwiftUI

@main
struct MetricMeasurementiOSPoCApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentView()
            }
        }
    }
}


struct ContentView: View {
    @State private var model = TraceModel()

    var body: some View {
        List {
            if model.processes.count != 0 {
                Section("\(model.visibleProcesses.count) of \(model.processes.count) processes") {
                    ForEach(model.processes) {
                        ProcessRow($0)
                    }
                }
            }
        }
        .navigationTitle("Trace Processes")
        .searchable(
            text: $model.searchText,
            prompt: "Name, PID, or executable path"
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.capture() }
                } label: {
                    if model.isCapturing {
                        ProgressView()
                    } else {
                        Label("Capture", systemImage: "waveform.path.ecg")
                    }
                }
                .disabled(model.isCapturing)
            }
        }
    }

    func ProcessRow(_ process: TraceProcess) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(process.name)
                    .font(.headline)
                Spacer()
                Text("PID \(process.pid)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let path = process.executablePath {
                Text(path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if let uid = process.uid {
                Text("UID \(uid)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

@MainActor
@Observable
final class TraceModel {
    private(set) var processes: [TraceProcess] = []
    private(set) var visibleProcesses: [TraceProcess] = []
    private(set) var traceURL: URL?
    private(set) var isCapturing = false
    
    var searchText = "" {
        didSet { recomputeVisibleProcesses() }
    }


    func capture() async {
        isCapturing = true

        do {
            let url = try await TraceCaptureClient.capture()
            let parsedProcesses = try await Task.detached(priority: .userInitiated) {
                try ATRCProcessParser.parse(url: url)
            }.value

            traceURL = url
            processes = parsedProcesses
            recomputeVisibleProcesses()
            
        } catch {
            showAlert(error.localizedDescription)
        }

        isCapturing = false
    }

    private func recomputeVisibleProcesses() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            visibleProcesses = processes
            return
        }

        visibleProcesses = processes.filter { process in
            process.name.localizedCaseInsensitiveContains(query) ||
                String(process.pid).localizedCaseInsensitiveContains(query) ||
                process.executablePath?.localizedCaseInsensitiveContains(query) == true
        }
    }
    
    func showAlert(_ msg: String) {
        let keyWindow = UIWindow.value(forKey: "keyWindow") as! UIWindow
        let alert = UIAlertController(title: "", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
        keyWindow.rootViewController!.present(alert, animated: true, completion: nil)
    }
}

private enum TraceCaptureClient {
    static func capture() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            TraceCapture.capture { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: error ?? makeErr())
                }
            }
        }
    }
    
    static func makeErr() -> NSError {
        NSError(
            domain: "MetricMeasurementiOSPoC", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Trace capture failed"]
        )
    }
}
