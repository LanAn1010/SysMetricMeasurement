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
    @State private var controller = TraceController()

    var body: some View {
        List {
            if controller.processes.count != 0 {
                Section("\(controller.visibleProcesses.count) of \(controller.processes.count) processes") {
                    ForEach(controller.visibleProcesses) {
                        ProcessNavigationRow(
                            name: $0.name,
                            processIdentifier: $0.pid,
                            executablePath: $0.executablePath
                        )
                    }
                }
            }
        }
        .navigationTitle("Trace Processes")
        .searchable(text: $controller.searchText, prompt: "Name, PID, or executable path")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await controller.capture() }
                } label: {
                    if controller.isCapturing {
                        ProgressView()
                    } else {
                        Label("Capture", systemImage: "waveform.path.ecg")
                    }
                }
                .disabled(controller.isCapturing)
            }
        }
        .overlay {
            if controller.visibleProcesses.isEmpty {
                ContentUnavailableView.search
            }
        }
    }

}

private struct ProcessNavigationRow: View {
    let name: String
    let processIdentifier: Int32
    let executablePath: String?

    var body: some View {
        NavigationLink {
            ProcessMetricsView(
                processName: name,
                processIdentifier: processIdentifier,
                executablePath: executablePath
            )
        } label: {
            ProcessRow(
                name: name,
                processIdentifier: processIdentifier,
                executablePath: executablePath
            )
        }
    }
}

private struct ProcessRow: View {
    let name: String
    let processIdentifier: Int32
    let executablePath: String?

    var body: some View {
        VStack(alignment: .leading) {
            HStack(spacing: 0) {
                Text(name)
                Spacer()
                Text("PID ") + Text(processIdentifier.formatted()).foregroundStyle(.blue.gradient)
            }
            .foregroundStyle(.secondary)
            .font(.subheadline.weight(.medium))
            .textCase(.uppercase)
            
            if let executablePath {
                Text(executablePath)
                    .textScale(.secondary)
                    .lineLimit(2)
                    
            }
        }
        .padding(.vertical, 2)
    }
}

@MainActor
@Observable
final class TraceController {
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
