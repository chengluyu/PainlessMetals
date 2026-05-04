import SwiftUI

enum HostKind {
    case editor
    case terminal
    case other
}

struct Host: Equatable, Identifiable {
    let id: String
    let label: String
    let kind: HostKind
    let symbol: String
    let color: Color
    let pattern: String

    static func == (lhs: Host, rhs: Host) -> Bool { lhs.id == rhs.id }
}

enum HostCatalog {
    // Order matters: more specific bundle names first (e.g. "Insiders" before plain "VS Code").
    static let all: [Host] = [
        // Editors / IDEs
        Host(id: "vscode-insiders", label: "VS Code Insiders", kind: .editor,
             symbol: "chevron.left.forwardslash.chevron.right", color: .green,
             pattern: "Visual Studio Code - Insiders.app/"),
        Host(id: "vscode", label: "VS Code", kind: .editor,
             symbol: "chevron.left.forwardslash.chevron.right", color: .blue,
             pattern: "Visual Studio Code.app/"),
        Host(id: "vscodium-insiders", label: "VSCodium Insiders", kind: .editor,
             symbol: "chevron.left.forwardslash.chevron.right", color: .mint,
             pattern: "VSCodium - Insiders.app/"),
        Host(id: "vscodium", label: "VSCodium", kind: .editor,
             symbol: "chevron.left.forwardslash.chevron.right", color: .mint,
             pattern: "VSCodium.app/"),
        Host(id: "cursor", label: "Cursor", kind: .editor,
             symbol: "cursorarrow.rays", color: .orange,
             pattern: "Cursor.app/"),
        Host(id: "windsurf", label: "Windsurf", kind: .editor,
             symbol: "wind", color: .teal,
             pattern: "Windsurf.app/"),
        Host(id: "zed-preview", label: "Zed Preview", kind: .editor,
             symbol: "moon.stars.fill", color: .purple,
             pattern: "Zed Preview.app/"),
        Host(id: "zed", label: "Zed", kind: .editor,
             symbol: "moon.stars.fill", color: .purple,
             pattern: "Zed.app/"),
        Host(id: "sublime", label: "Sublime Text", kind: .editor,
             symbol: "doc.text.fill", color: .yellow,
             pattern: "Sublime Text.app/"),
        Host(id: "fleet", label: "Fleet", kind: .editor,
             symbol: "airplane", color: .cyan,
             pattern: "Fleet.app/"),
        Host(id: "intellij-ce", label: "IntelliJ IDEA CE", kind: .editor,
             symbol: "hammer.fill", color: .pink,
             pattern: "IntelliJ IDEA CE.app/"),
        Host(id: "intellij", label: "IntelliJ IDEA", kind: .editor,
             symbol: "hammer.fill", color: .pink,
             pattern: "IntelliJ IDEA.app/"),
        Host(id: "rustrover", label: "RustRover", kind: .editor,
             symbol: "hammer.fill", color: .orange,
             pattern: "RustRover.app/"),
        Host(id: "pycharm", label: "PyCharm", kind: .editor,
             symbol: "hammer.fill", color: .green,
             pattern: "PyCharm.app/"),
        Host(id: "antigravity", label: "Antigravity", kind: .editor,
             symbol: "globe", color: .indigo,
             pattern: "Antigravity.app/"),
        Host(id: "neovide", label: "Neovide", kind: .editor,
             symbol: "n.square.fill", color: .green,
             pattern: "Neovide.app/"),
        // Agentic / AI clients that often spawn dev tooling
        Host(id: "claude", label: "Claude", kind: .editor,
             symbol: "sparkles", color: .orange,
             pattern: "Claude.app/"),
        Host(id: "codex", label: "Codex", kind: .editor,
             symbol: "sparkles", color: .blue,
             pattern: "Codex.app/"),
        // Terminal emulators
        Host(id: "iterm", label: "iTerm2", kind: .terminal,
             symbol: "terminal.fill", color: .indigo,
             pattern: "iTerm.app/"),
        Host(id: "ghostty", label: "Ghostty", kind: .terminal,
             symbol: "terminal.fill", color: .purple,
             pattern: "Ghostty.app/"),
        Host(id: "terminal", label: "Terminal", kind: .terminal,
             symbol: "terminal.fill", color: .gray,
             pattern: "/Terminal.app/"),
        Host(id: "alacritty", label: "Alacritty", kind: .terminal,
             symbol: "terminal.fill", color: .red,
             pattern: "Alacritty.app/"),
        Host(id: "wezterm", label: "WezTerm", kind: .terminal,
             symbol: "terminal.fill", color: .blue,
             pattern: "WezTerm.app/"),
        Host(id: "kitty", label: "kitty", kind: .terminal,
             symbol: "terminal.fill", color: .yellow,
             pattern: "kitty.app/"),
        Host(id: "warp", label: "Warp", kind: .terminal,
             symbol: "terminal.fill", color: .pink,
             pattern: "Warp.app/"),
        Host(id: "tabby", label: "Tabby", kind: .terminal,
             symbol: "terminal.fill", color: .blue,
             pattern: "Tabby.app/"),
        Host(id: "rio", label: "Rio", kind: .terminal,
             symbol: "terminal.fill", color: .red,
             pattern: "Rio.app/"),
        Host(id: "hyper", label: "Hyper", kind: .terminal,
             symbol: "terminal.fill", color: .black,
             pattern: "Hyper.app/")
    ]

    /// Strings whose presence in a parent's command line means we should keep
    /// walking — they sit between the real host and the Java process.
    static let transparentBasenames: Set<String> = [
        "zsh", "bash", "sh", "fish", "dash", "ksh", "tcsh", "csh",
        "login", "script", "sudo", "su", "env",
        "tmux", "screen", "expect"
    ]

    static func match(commandLine: String) -> Host? {
        for host in all where commandLine.contains(host.pattern) {
            return host
        }
        return nil
    }

    static func isTransparent(executable: String) -> Bool {
        let basename = (executable as NSString).lastPathComponent
        return transparentBasenames.contains(basename)
    }
}

enum HostStatus: Equatable {
    case host(Host)
    case orphaned
    case unknown(String)

    var label: String {
        switch self {
        case .host(let h): return h.label
        case .orphaned: return "Orphaned"
        case .unknown(let name): return "Other: \(name)"
        }
    }

    var color: Color {
        switch self {
        case .host(let h): return h.color
        case .orphaned: return .orange
        case .unknown: return .gray
        }
    }

    var symbol: String {
        switch self {
        case .host(let h): return h.symbol
        case .orphaned: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    var isOrphaned: Bool {
        if case .orphaned = self { return true }
        return false
    }
}
