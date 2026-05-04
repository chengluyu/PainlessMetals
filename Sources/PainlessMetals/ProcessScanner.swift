import Foundation
import Darwin

enum ProcessScanner {

    static func scan() -> [JavaProcess] {
        let raw = listProcesses()
        let javas = raw.filter { isJava(executable: $0.executable) }
        return javas.map { entry in
            let cwd = workingDirectory(for: entry.pid)
            let parents = parentChain(startingFrom: entry.ppid, fullTable: raw)
            let kind = classify(command: entry.command)
            let project = projectPath(kind: kind, cwd: cwd, command: entry.command)
            let host = hostStatus(ppid: entry.ppid, parents: parents)
            return JavaProcess(
                pid: entry.pid,
                ppid: entry.ppid,
                elapsedSeconds: entry.elapsedSeconds,
                executable: entry.executable,
                command: entry.command,
                cwd: cwd,
                parentChain: parents,
                kind: kind,
                projectPath: project,
                hostStatus: host
            )
        }
        .sorted { lhs, rhs in
            // Orphans first (most useful), then by elapsed time desc.
            if lhs.hostStatus.isOrphaned != rhs.hostStatus.isOrphaned {
                return lhs.hostStatus.isOrphaned
            }
            return lhs.elapsedSeconds > rhs.elapsedSeconds
        }
    }

    // MARK: - ps

    private struct PSEntry {
        let pid: Int32
        let ppid: Int32
        let elapsedSeconds: Int
        let executable: String
        let command: String
    }

    private static func listProcesses() -> [PSEntry] {
        // -E breaks command output sometimes; we use -axww + -o with command last so the whole tail of the line is the command line.
        let output = run("/bin/ps", arguments: ["-axwwo", "pid=,ppid=,etime=,command="]) ?? ""
        var entries: [PSEntry] = []
        for line in output.split(separator: "\n") {
            let trimmed = line.drop(while: { $0 == " " })
            // Take the first three whitespace-separated tokens, the rest is command.
            var iter = trimmed.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).makeIterator()
            guard let pidStr = iter.next(),
                  let ppidStr = iter.next(),
                  let etime = iter.next(),
                  let command = iter.next() else { continue }
            guard let pid = Int32(pidStr), let ppid = Int32(ppidStr) else { continue }
            let exe = String(command.split(separator: " ", maxSplits: 1).first ?? "")
            entries.append(PSEntry(
                pid: pid,
                ppid: ppid,
                elapsedSeconds: parseEtime(String(etime)),
                executable: exe,
                command: String(command)
            ))
        }
        return entries
    }

    private static func isJava(executable: String) -> Bool {
        // Match a java binary: ends in /java or is exactly "java".
        let last = (executable as NSString).lastPathComponent
        return last == "java"
    }

    // MARK: - lsof for cwd

    private static func workingDirectory(for pid: Int32) -> String? {
        // -a + -p + -d cwd returns one record. -Fn prints the name on a line beginning with "n".
        guard let output = run("/usr/sbin/lsof", arguments: ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"]) else {
            return nil
        }
        for line in output.split(separator: "\n") {
            if line.hasPrefix("n") {
                let path = String(line.dropFirst())
                if !path.isEmpty { return path }
            }
        }
        return nil
    }

    // MARK: - parent chain

    private static func parentChain(startingFrom ppid: Int32, fullTable: [PSEntry]) -> [ParentInfo] {
        var chain: [ParentInfo] = []
        var current = ppid
        var seen = Set<Int32>()
        while current > 1, !seen.contains(current), chain.count < 20 {
            seen.insert(current)
            if let entry = fullTable.first(where: { $0.pid == current }) {
                chain.append(ParentInfo(pid: entry.pid, command: entry.command))
                current = entry.ppid
            } else if let cmd = lookupSingle(pid: current) {
                let parts = cmd.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                let nextPPID = Int32(parts.first.map(String.init) ?? "") ?? -1
                let cmdline = parts.count > 1 ? String(parts[1]) : ""
                chain.append(ParentInfo(pid: current, command: cmdline))
                current = nextPPID
            } else {
                break
            }
        }
        return chain
    }

    private static func lookupSingle(pid: Int32) -> String? {
        // Returns "<ppid> <command>".
        guard let out = run("/bin/ps", arguments: ["-p", "\(pid)", "-o", "ppid=,command="]) else { return nil }
        return out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - classification

    private static func classify(command: String) -> ProcessKind {
        if command.contains("-Dmetals.client=") || command.contains("scalameta/metals") { return .metals }
        if command.contains("ltex-ls") || command.contains("LtexLanguageServerLauncher") { return .ltex }
        if command.contains("bloop-frontend") || command.contains("bloop.client") || command.contains("bloop/daemon") { return .bloop }
        if command.contains("/sbt-launch") || command.contains("xsbt.boot.Boot") || command.contains("sbt.script=") { return .sbt }
        if command.contains("scala-cli") || command.contains("scala/scala-compiler") { return .scala }
        return .other
    }

    private static func projectPath(kind: ProcessKind, cwd: String?, command: String) -> String? {
        // cwd is the most reliable indicator for Metals/ltex/sbt.
        if let cwd, !cwd.isEmpty { return cwd }
        return nil
    }

    // MARK: - host status

    private static func hostStatus(ppid: Int32, parents: [ParentInfo]) -> HostStatus {
        // First pass: any ancestor's full command line contains a known host bundle path.
        for parent in parents {
            if let host = HostCatalog.match(commandLine: parent.command) {
                return .host(host)
            }
        }
        // No known host found. If the parent died and we re-parented to launchd,
        // the original IDE has been closed.
        if ppid == 1 || parents.isEmpty {
            return .orphaned
        }
        // Otherwise return the first ancestor that isn't a transparent helper
        // (login, shells, sudo, su, env, tmux, screen).
        for parent in parents {
            let exe = String(parent.command.split(separator: " ", maxSplits: 1).first ?? "")
            if HostCatalog.isTransparent(executable: exe) { continue }
            return .unknown(friendlyAppName(from: exe))
        }
        // Whole chain was transparent helpers — almost certainly launched from a
        // terminal we don't recognize. Mark as orphaned-ish.
        return .orphaned
    }

    private static func friendlyAppName(from exe: String) -> String {
        // /Applications/Foo.app/Contents/MacOS/Foo  -> "Foo"
        if let appRange = exe.range(of: ".app/") {
            let prefix = String(exe[..<appRange.lowerBound])
            let name = (prefix as NSString).lastPathComponent
            if !name.isEmpty { return name }
        }
        return (exe as NSString).lastPathComponent
    }

    // MARK: - etime parsing

    static func parseEtime(_ s: String) -> Int {
        var rest = s
        var days = 0
        if let dash = rest.firstIndex(of: "-") {
            days = Int(rest[..<dash]) ?? 0
            rest = String(rest[rest.index(after: dash)...])
        }
        let parts = rest.split(separator: ":").map(String.init)
        var hh = 0, mm = 0, ss = 0
        switch parts.count {
        case 1: ss = Int(parts[0]) ?? 0
        case 2: mm = Int(parts[0]) ?? 0; ss = Int(parts[1]) ?? 0
        case 3: hh = Int(parts[0]) ?? 0; mm = Int(parts[1]) ?? 0; ss = Int(parts[2]) ?? 0
        default: break
        }
        return days * 86400 + hh * 3600 + mm * 60 + ss
    }

    // MARK: - shell helper

    private static func run(_ path: String, arguments: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    // MARK: - kill

    static func kill(pid: Int32, force: Bool) -> Bool {
        let signal = force ? SIGKILL : SIGTERM
        return Darwin.kill(pid, signal) == 0
    }

    static func isAlive(pid: Int32) -> Bool {
        // kill with sig 0 doesn't send a signal; checks delivery.
        return Darwin.kill(pid, 0) == 0
    }
}
