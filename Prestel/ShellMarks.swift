import AppKit
import UserNotifications

/// One OSC 133 action. SwiftTerm already parses these to place prompt rows
/// (that is what "Jump to Previous Prompt" uses), but it drops command start
/// and end, so the session also observes them here for timing and exit codes.
enum ShellMark: Equatable {
    case promptStart
    case promptEnd
    case commandStart(commandLine: String?)
    case commandEnd(exitCode: Int?)

    /// `payload` is the OSC body after `133;`, e.g. `A`, `B`, `C`, `D;0`.
    init?(payload: [UInt8]) {
        guard let first = payload.first else { return nil }
        let fields = String(decoding: payload, as: UTF8.self).split(separator: ";", omittingEmptySubsequences: false)
        switch first {
        case UInt8(ascii: "A"), UInt8(ascii: "N"): self = .promptStart
        case UInt8(ascii: "B"): self = .promptEnd
        case UInt8(ascii: "C"):
            var commandLine: String?
            if let encoded = fields.dropFirst().first(where: { $0.hasPrefix("cmdline_url=") })?.dropFirst(12),
               let decoded = String(encoded).removingPercentEncoding, !decoded.isEmpty, decoded.utf8.count <= 1024 {
                commandLine = decoded
            } else if let encoded = fields.dropFirst().first(where: { $0.hasPrefix("cmd=") })?.dropFirst(4),
               let data = Data(base64Encoded: String(encoded)), !data.isEmpty, data.count <= 1024 {
                commandLine = String(decoding: data, as: UTF8.self)
            }
            self = .commandStart(commandLine: commandLine)
        case UInt8(ascii: "D"):
            // Options such as `aid=1` may follow; the exit code is the first bare integer.
            let code = fields.dropFirst().first.flatMap { Int($0) }
            self = .commandEnd(exitCode: code)
        default: return nil
        }
    }
}

struct FinishedCommand: Equatable {
    var duration: TimeInterval
    var exitCode: Int?
}

/// Pairs command start and end marks into finished commands. A new prompt
/// while a command is still open means the shell never reported an end
/// (interrupted integration), so the command is dropped rather than guessed.
struct CommandTracker {
    private var startedAt: Date?
    var isRunning: Bool { startedAt != nil }

    mutating func handle(_ mark: ShellMark, at date: Date) -> FinishedCommand? {
        switch mark {
        case .commandStart:
            startedAt = date
        case .commandEnd(let exitCode):
            guard let start = startedAt else { return nil }
            startedAt = nil
            return FinishedCommand(duration: max(0, date.timeIntervalSince(start)), exitCode: exitCode)
        case .promptStart:
            startedAt = nil
        case .promptEnd:
            break
        }
        return nil
    }
}

/// "Command finished" notifications for long-running commands that end while
/// the user is looking elsewhere. Authorization is requested on first use.
@MainActor
enum CommandNotifier {
    static let defaultsKey = "notifyLongCommands"
    static let minimumDuration: TimeInterval = 10

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }

    static func shouldNotify(_ command: FinishedCommand, enabled: Bool, isVisible: Bool) -> Bool {
        enabled && !isVisible && command.duration >= minimumDuration
    }

    static func body(for command: FinishedCommand, title: String) -> String {
        let status = command.exitCode.map { $0 == 0 ? "Exit status 0" : "Failed with exit status \($0)" } ?? "Finished"
        return "\(status) in \(title) after \(format(command.duration))"
    }

    static func format(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }

    static func post(_ command: FinishedCommand, session: TerminalSession) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Command finished"
        content.body = body(for: command, title: session.displayTitle)
        content.sound = .default
        content.userInfo = ["tabID": session.id.uuidString]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { center.add(request) }
                }
            case .authorized, .provisional:
                center.add(request)
            default:
                break
            }
        }
    }
}

/// Why a tab wants the user. A session keeps only the latest one; viewing the
/// tab clears it.
struct SessionAttention: Equatable {
    enum Reason: Equatable {
        case commandFinished(FinishedCommand)
        case bell
        /// Desktop notification requested by the program (OSC 9, 99 or 777).
        /// CLI agents send these when they stop and wait for input.
        case notification(String)
    }

    var reason: Reason
    var date: Date
}

/// Message text of a terminal desktop notification, or nil for sequences that
/// share the code but are not notifications (ConEmu's `OSC 9;4` progress).
enum TerminalNotification {
    static let maximumLength = 200

    static func message(code: Int, payload: [UInt8]) -> String? {
        let text = String(decoding: payload, as: UTF8.self)
        switch code {
        case 9:
            if text.prefix(while: \.isNumber).count > 0, text.drop(while: \.isNumber).first == ";" { return nil }
            return cleaned(text)
        case 777:
            let fields = text.split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard fields.first == "notify" else { return nil }
            let title = fields.count > 1 ? fields[1] : ""
            let body = fields.count > 2 ? fields[2] : ""
            return cleaned(body) ?? cleaned(title)
        case 99:
            guard let separator = text.firstIndex(of: ";") else { return nil }
            let metadata = text[..<separator]
            var body = String(text[text.index(after: separator)...])
            if metadata.split(separator: ":").contains("e=1") {
                guard let data = Data(base64Encoded: body) else { return nil }
                body = String(decoding: data, as: UTF8.self)
            }
            return cleaned(body)
        default:
            return nil
        }
    }

    private static func cleaned(_ text: String) -> String? {
        let visible = String(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return visible.isEmpty ? nil : String(visible.prefix(maximumLength))
    }
}

/// `OSC 7501` program status or `OSC 9;4` progress from the running program.
enum ProgramActivity: Equatable, Sendable {
    case statusQuery
    case status(id: String?, state: String)
    case progress(active: Bool)

    static let statusQueryReply = Array("\u{1b}]7501;?\u{1b}\\".utf8)

    init?(code: Int, payload: [UInt8]) {
        let text = String(decoding: payload, as: UTF8.self)
        switch code {
        case 7501:
            if text.hasPrefix("?") {
                self = .statusQuery
                return
            }
            var state: String?
            var id: String?
            for pair in text.split(separator: ":") {
                guard let equals = pair.firstIndex(of: "=") else { continue }
                let value = String(pair[pair.index(after: equals)...])
                switch pair[..<equals] {
                case "state": state = value
                case "id": id = value
                default: break
                }
            }
            guard let state, !state.isEmpty else { return nil }
            self = .status(id: id, state: state)
        case 9:
            let fields = text.split(separator: ";", omittingEmptySubsequences: false)
            guard fields.count >= 2, fields[0] == "4", let value = Int(fields[1]) else { return nil }
            self = .progress(active: value == 1 || value == 3)
        default:
            return nil
        }
    }

    /// A program's own spinner frame is dropped always, since it stays frozen in
    /// the title after the program stops; its idle glyph only while the sidebar spinner shows.
    static func sidebarTitle(_ title: String, isWorking: Bool) -> String {
        guard let first = title.unicodeScalars.first,
              isSpinnerFrame(first) || (isWorking && "✳✶✻✽✢".unicodeScalars.contains(first)) else { return title }
        let rest = title.unicodeScalars.dropFirst().drop { " -–—·".unicodeScalars.contains($0) }
        let stripped = String(String.UnicodeScalarView(rest))
        return stripped.isEmpty ? title : stripped
    }

    private static func isSpinnerFrame(_ scalar: Unicode.Scalar) -> Bool {
        (0x2801...0x28FF).contains(scalar.value) || "◐◓◑◒".unicodeScalars.contains(scalar)
    }
}
