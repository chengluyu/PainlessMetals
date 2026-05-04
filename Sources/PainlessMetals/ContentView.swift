import SwiftUI
import AppKit

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case off = 0
    case s2 = 2
    case s5 = 5
    case s10 = 10
    case s30 = 30
    case m1 = 60
    case m5 = 300

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .s2: return "Every 2 s"
        case .s5: return "Every 5 s"
        case .s10: return "Every 10 s"
        case .s30: return "Every 30 s"
        case .m1: return "Every minute"
        case .m5: return "Every 5 minutes"
        }
    }
}

@MainActor
final class ProcessListModel: ObservableObject {
    @Published var processes: [JavaProcess] = []
    @Published var lastScanned: Date?
    @Published var isScanning = false
    @Published var statusMessage: String = ""

    private var refreshTask: Task<Void, Never>?

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        Task.detached(priority: .userInitiated) {
            let scanned = ProcessScanner.scan()
            await MainActor.run {
                self.processes = scanned
                self.lastScanned = Date()
                self.isScanning = false
            }
        }
    }

    func setAutoRefresh(seconds: Int) {
        refreshTask?.cancel()
        refreshTask = nil
        guard seconds > 0 else { return }
        let ns = UInt64(seconds) * 1_000_000_000
        refreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: ns)
                if Task.isCancelled { break }
                self?.refresh()
            }
        }
    }

    func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func kill(pid: Int32, force: Bool) {
        let ok = ProcessScanner.kill(pid: pid, force: force)
        statusMessage = ok
            ? "Sent \(force ? "SIGKILL" : "SIGTERM") to PID \(pid)."
            : "Failed to signal PID \(pid)."
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            self?.refresh()
        }
    }
}

struct ContentView: View {
    @StateObject private var model = ProcessListModel()
    @State private var pendingKill: JavaProcess?
    @State private var forceKill: Bool = false

    @AppStorage("refreshIntervalSeconds") private var refreshIntervalSeconds: Int = RefreshInterval.s5.rawValue
    @AppStorage("refreshOnActivate") private var refreshOnActivate: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()
            if model.processes.isEmpty {
                emptyState
            } else {
                Table(model.processes) {
                    TableColumn("PID") { p in
                        Text("\(p.pid)").monospacedDigit()
                    }
                    .width(min: 60, ideal: 70, max: 90)

                    TableColumn("Kind") { p in
                        Text(p.kind.rawValue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(kindColor(p.kind).opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(kindColor(p.kind))
                    }
                    .width(min: 70, ideal: 90, max: 110)

                    TableColumn("Project") { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text((p.projectPath.map { ($0 as NSString).lastPathComponent }) ?? "—")
                                .fontWeight(.medium)
                            Text(p.projectDisplay)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .width(min: 200, ideal: 280)

                    TableColumn("Running for") { p in
                        Text(p.elapsedDisplay).monospacedDigit()
                    }
                    .width(min: 90, ideal: 110, max: 140)

                    TableColumn("Host") { p in
                        statusBadge(p.hostStatus)
                    }
                    .width(min: 140, ideal: 170, max: 220)

                    TableColumn("Action") { p in
                        HStack(spacing: 6) {
                            Button {
                                forceKill = false
                                pendingKill = p
                            } label: {
                                Label("Kill", systemImage: "xmark.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)

                            Button {
                                forceKill = true
                                pendingKill = p
                            } label: {
                                Label("Force", systemImage: "bolt.fill")
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .help("Send SIGKILL instead of SIGTERM")
                        }
                    }
                    .width(min: 160, ideal: 170, max: 200)
                }
            }
            Divider()
            footer
        }
        .onAppear {
            model.setAutoRefresh(seconds: refreshIntervalSeconds)
            model.refresh()
        }
        .onDisappear {
            model.stopAutoRefresh()
        }
        .onChange(of: refreshIntervalSeconds) { _, newValue in
            model.setAutoRefresh(seconds: newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if refreshOnActivate { model.refresh() }
        }
        .alert(
            killAlertTitle,
            isPresented: Binding(
                get: { pendingKill != nil },
                set: { if !$0 { pendingKill = nil } }
            ),
            presenting: pendingKill
        ) { proc in
            Button("Cancel", role: .cancel) { pendingKill = nil }
            Button(forceKill ? "Force kill" : "Terminate", role: .destructive) {
                model.kill(pid: proc.pid, force: forceKill)
                pendingKill = nil
            }
        } message: { proc in
            Text(killAlertMessage(for: proc))
        }
    }

    private var controlBar: some View {
        HStack(spacing: 12) {
            Picker(selection: $refreshIntervalSeconds) {
                ForEach(RefreshInterval.allCases) { interval in
                    Text(interval.label).tag(interval.rawValue)
                }
            } label: {
                Label("Auto-refresh", systemImage: "arrow.triangle.2.circlepath")
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 200)

            Toggle(isOn: $refreshOnActivate) {
                Label("Refresh on focus", systemImage: "eye")
            }
            .toggleStyle(.checkbox)
            .help("Refresh whenever this window comes to the foreground")

            Spacer()

            if model.isScanning {
                ProgressView().controlSize(.small)
            }

            Button {
                model.refresh()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.isScanning)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("\(model.processes.count) java process\(model.processes.count == 1 ? "" : "es")")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let last = model.lastScanned {
                Text("• Last scan: \(last, formatter: timeFormatter)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.statusMessage.isEmpty {
                Text("• \(model.statusMessage)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var killAlertTitle: String {
        guard let p = pendingKill else { return "" }
        return forceKill ? "Force kill PID \(p.pid)?" : "Terminate PID \(p.pid)?"
    }

    private func killAlertMessage(for p: JavaProcess) -> String {
        let project = p.projectPath.map { JavaProcess.shorten(path: $0) } ?? "(unknown)"
        let signal = forceKill ? "SIGKILL (cannot be ignored)" : "SIGTERM (graceful)"
        return "\(p.kind.rawValue) — \(project)\nHost: \(p.hostStatus.label)\n\nWill send \(signal)."
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "checkmark.seal")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No Java processes running.")
                .font(.headline)
            Text("Cleanup achieved!")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func statusBadge(_ status: HostStatus) -> some View {
        HStack(spacing: 4) {
            Image(systemName: status.symbol)
            Text(status.label).lineLimit(1)
        }
        .font(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(status.color.opacity(0.15))
        .clipShape(Capsule())
        .foregroundStyle(status.color)
    }

    private func kindColor(_ kind: ProcessKind) -> Color {
        switch kind {
        case .metals: return .purple
        case .bloop: return .indigo
        case .ltex: return .teal
        case .sbt: return .brown
        case .scala: return .red
        case .other: return .gray
        }
    }

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .medium
        f.dateStyle = .none
        return f
    }()
}
