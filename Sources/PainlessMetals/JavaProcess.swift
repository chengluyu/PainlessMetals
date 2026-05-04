import Foundation

enum ProcessKind: String {
    case metals = "Metals"
    case bloop = "Bloop"
    case ltex = "ltex-ls"
    case sbt = "sbt"
    case scala = "Scala"
    case other = "Java"
}

struct JavaProcess: Identifiable, Equatable {
    let pid: Int32
    let ppid: Int32
    let elapsedSeconds: Int
    let executable: String
    let command: String
    let cwd: String?
    let parentChain: [ParentInfo]
    let kind: ProcessKind
    let projectPath: String?
    let hostStatus: HostStatus

    var id: Int32 { pid }

    var projectDisplay: String {
        guard let p = projectPath else { return "—" }
        return JavaProcess.shorten(path: p)
    }

    var elapsedDisplay: String {
        let s = elapsedSeconds
        let days = s / 86400
        let hours = (s % 86400) / 3600
        let mins = (s % 3600) / 60
        let secs = s % 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        if mins > 0 { return "\(mins)m \(secs)s" }
        return "\(secs)s"
    }

    static func shorten(path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

struct ParentInfo: Equatable {
    let pid: Int32
    let command: String
}
