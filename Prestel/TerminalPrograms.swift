import Foundation

enum TerminalProgramCategory: String, Equatable, Sendable {
    case ai, editor, git, runtime, infrastructure, database, system
}

enum TerminalProgramInteraction: Equatable, Sendable {
    case session
    case transient
}

enum TerminalProgramIcon: Hashable, Equatable, Sendable {
    case asset(String)
    case sfSymbol(String)

    static let terminal = TerminalProgramIcon.sfSymbol("apple.terminal.fill")
}

struct TerminalProgram: Equatable, Identifiable, Sendable {
    let id: String
    let displayName: String
    let executables: Set<String>
    let aliases: Set<String>
    let packageNames: Set<String>
    let icon: TerminalProgramIcon
    let category: TerminalProgramCategory
    let interaction: TerminalProgramInteraction

    var names: Set<String> { executables.union(aliases) }
}

struct TerminalProgramResolution: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case executable(String)
        case package(String)
        case processArguments
    }

    let program: TerminalProgram
    let source: Source
}

enum TerminalProgramRegistry {
    static let fallbackIcon = TerminalProgramIcon.terminal

    static let programs: [TerminalProgram] = [
        program("claude", "Claude", ["claude"], [], ["@anthropic-ai/claude-code"], .asset("claude"), .ai, .session),
        program("codex", "Codex", ["codex"], [], ["@openai/codex"], .asset("codex"), .ai, .session),
        program("devin", "Devin", ["devin"], [], ["devin"], .asset("devin"), .ai, .session),
        program("antigravity", "Antigravity", ["agy", "antigravity"], [], [], .asset("antigravity"), .ai, .session),
        program("opencode", "OpenCode", ["opencode"], [], ["opencode-ai", "@opencode/cli"], .asset("opencode"), .ai, .session),
        program("cline", "Cline", ["cline"], [], ["cline"], .asset("cline"), .ai, .session),
        program("commandcode", "Command Code", ["commandcode", "command-code", "cmd", "cmdc"], [], ["command-code"], .asset("commandcode"), .ai, .session),
        program("kilocode", "Kilo Code", ["kilocode", "kilo"], [], ["@kilocode/cli"], .asset("kilocode"), .ai, .session),
        program("aider", "Aider", ["aider"], [], ["aider-chat"], .asset("aider"), .ai, .session),
        program("gemini", "Gemini CLI", ["gemini"], [], ["@google/gemini-cli"], .asset("googlegemini"), .ai, .session),
        program("copilot", "Copilot CLI", ["copilot"], [], ["@github/copilot"], .asset("githubcopilot"), .ai, .session),
        program("cursor-agent", "Cursor Agent", ["cursor-agent", "agent"], [], [], .asset("cursor"), .ai, .session),
        program("amp", "Amp", ["amp"], [], ["@ampcode/cli", "@sourcegraph/amp"], .asset("amp"), .ai, .session),
        program("goose", "Goose", ["goose"], [], ["@aaif/goose", "@aaif/goose-acp"], .asset("goose"), .ai, .session),
        program("qwen", "Qwen Code", ["qwen"], [], ["@qwen-code/qwen-code"], .asset("qwen"), .ai, .session),
        program("kimi", "Kimi Code", ["kimi"], [], ["@moonshot-ai/kimi-code"], .asset("kimi"), .ai, .session),
        program("openhands", "OpenHands", ["openhands"], [], ["openhands"], .asset("openhands"), .ai, .session),
        program("grok", "Grok Build", ["grok"], [], [], .asset("grok"), .ai, .session),
        program("mistral-vibe", "Mistral Vibe", ["vibe", "vibe-acp"], [], ["mistral-vibe"], .asset("mistral"), .ai, .session),

        program("neovim", "Neovim", ["nvim"], [], [], .asset("neovim"), .editor, .session),
        program("vim", "Vim", ["vim", "vi"], [], [], .asset("vim"), .editor, .session),
        program("emacs", "Emacs", ["emacs", "emacsclient"], [], [], .asset("gnuemacs"), .editor, .session),
        program("nano", "Nano", ["nano"], [], [], .asset("nano"), .editor, .session),
        program("helix", "Helix", ["hx", "helix"], [], [], .asset("helix"), .editor, .session),

        program("git", "Git", ["git"], [], [], .asset("git"), .git, .transient),
        program("github", "GitHub CLI", ["gh"], [], [], .asset("github"), .git, .transient),
        program("gitlab", "GitLab CLI", ["glab"], [], [], .asset("gitlab"), .git, .transient),
        program("lazygit", "lazygit", ["lazygit"], [], [], .asset("lazygit"), .git, .session),
        program("tig", "tig", ["tig"], [], [], .sfSymbol("arrow.triangle.branch"), .git, .session),
        program("delta", "delta", ["delta"], [], [], .asset("delta"), .git, .session),

        program("node", "Node.js", ["node"], [], [], .asset("nodedotjs"), .runtime, .transient),
        program("npm", "npm", ["npm"], [], [], .asset("npm"), .runtime, .transient),
        program("npx", "npx", ["npx"], [], [], .asset("npm"), .runtime, .transient),
        program("bun", "Bun", ["bun"], [], [], .asset("bun"), .runtime, .transient),
        program("bunx", "bunx", ["bunx"], [], [], .asset("bun"), .runtime, .transient),
        program("pnpm", "pnpm", ["pnpm"], [], [], .asset("pnpm"), .runtime, .transient),
        program("yarn", "Yarn", ["yarn"], [], [], .asset("yarn"), .runtime, .transient),
        program("python", "Python", ["python", "python3"], [], [], .asset("python"), .runtime, .transient),
        program("pip", "pip", ["pip", "pip3"], [], [], .asset("pypi"), .runtime, .transient),
        program("pipx", "pipx", ["pipx"], [], [], .asset("pipx"), .runtime, .transient),
        program("uv", "uv", ["uv"], [], [], .asset("uv"), .runtime, .transient),
        program("uvx", "uvx", ["uvx"], [], [], .asset("uv"), .runtime, .transient),
        program("cargo", "Cargo", ["cargo"], [], [], .asset("rust"), .runtime, .transient),
        program("go", "Go", ["go"], [], [], .asset("go"), .runtime, .transient),
        program("ruby", "Ruby", ["ruby"], [], [], .asset("ruby"), .runtime, .transient),
        program("java", "Java", ["java"], [], [], .asset("openjdk"), .runtime, .transient),
        program("dotnet", ".NET", ["dotnet"], [], [], .asset("dotnet"), .runtime, .transient),

        program("docker", "Docker", ["docker"], [], [], .asset("docker"), .infrastructure, .transient),
        program("kubectl", "kubectl", ["kubectl"], [], [], .asset("kubernetes"), .infrastructure, .transient),
        program("helm", "Helm", ["helm"], [], [], .asset("helm"), .infrastructure, .transient),
        program("terraform", "Terraform", ["terraform"], [], [], .asset("terraform"), .infrastructure, .transient),
        program("ansible", "Ansible", ["ansible", "ansible-playbook"], [], [], .asset("ansible"), .infrastructure, .transient),
        program("ssh", "SSH", ["ssh", "mosh"], [], [], .asset("openbsd"), .infrastructure, .session),
        program("tmux", "tmux", ["tmux"], [], [], .asset("tmux"), .infrastructure, .session),

        program("postgresql", "PostgreSQL", ["psql"], [], [], .asset("postgresql"), .database, .session),
        program("mysql", "MySQL", ["mysql"], [], [], .asset("mysql"), .database, .session),
        program("sqlite", "SQLite", ["sqlite3"], [], [], .asset("sqlite"), .database, .session),
        program("redis", "Redis", ["redis-cli"], [], [], .asset("redis"), .database, .session),
        program("mongodb", "MongoDB", ["mongosh"], [], [], .asset("mongodb"), .database, .session),

        program("htop", "htop", ["htop"], [], [], .asset("htop"), .system, .session),
        program("curl", "curl", ["curl"], [], [], .asset("curl"), .system, .transient),
        program("wget", "wget", ["wget"], [], [], .asset("gnu"), .system, .transient),
        program("rsync", "rsync", ["rsync"], [], [], .sfSymbol("arrow.left.arrow.right"), .system, .transient),
    ]

    private static func program(
        _ id: String,
        _ displayName: String,
        _ executables: Set<String>,
        _ aliases: Set<String>,
        _ packageNames: Set<String>,
        _ icon: TerminalProgramIcon,
        _ category: TerminalProgramCategory,
        _ interaction: TerminalProgramInteraction
    ) -> TerminalProgram {
        TerminalProgram(
            id: id,
            displayName: displayName,
            executables: Set(executables.map(normalize)),
            aliases: Set(aliases.map(normalize)),
            packageNames: Set(packageNames.map { $0.lowercased() }),
            icon: icon,
            category: category,
            interaction: interaction
        )
    }

    static func normalize(_ token: String) -> String {
        URL(fileURLWithPath: token).lastPathComponent.lowercased()
    }

    static func program(forExecutable token: String) -> TerminalProgram? {
        let name = normalize(token)
        if let registered = programs.first(where: { $0.names.contains(name) }) { return registered }
        guard let key = TerminalProgramIconCatalog.canonicalKey(forExecutable: name) else { return nil }
        return TerminalProgram(
            id: "catalog-" + key,
            displayName: TerminalProgramIconCatalog.title(for: key) ?? name,
            executables: [name],
            aliases: [],
            packageNames: [],
            icon: .asset(key),
            category: .system,
            interaction: .transient
        )
    }

    static func packageName(fromSpec spec: String) -> String {
        var value = spec.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("npm:") { value.removeFirst(4) }
        if value.hasPrefix("py:") || value.hasPrefix("pip:") {
            value = String(value.dropFirst(3))
        }
        if value.hasPrefix("@") {
            guard let slash = value.firstIndex(of: "/") else { return value }
            let afterSlash = value.index(after: slash)
            if let version = value[afterSlash...].firstIndex(of: "@") {
                return String(value[..<version])
            }
            return value
        }
        if let version = value.firstIndex(of: "@") {
            return String(value[..<version])
        }
        return value
    }

    static func program(forPackage spec: String) -> TerminalProgram? {
        let package = packageName(fromSpec: spec)
        if let registered = programs.first(where: { $0.packageNames.contains(package) }) { return registered }
        let executableName = package.split(separator: "/").last.map(String.init) ?? package
        return program(forExecutable: executableName)
    }

    private static func isAssignment(_ token: String) -> Bool {
        guard let equal = token.firstIndex(of: "="), equal != token.startIndex else { return false }
        let name = token[..<equal]
        guard let first = name.first, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private enum Lexeme: Equatable {
        case word(String)
        case control(String)
    }

    private static func lexemes(in commandLine: String) -> [Lexeme] {
        var result: [Lexeme] = []
        var word = ""
        var quote: Character?
        var escaped = false
        func flushWord() {
            guard !word.isEmpty else { return }
            result.append(.word(word))
            word.removeAll()
        }
        var index = commandLine.startIndex
        while index < commandLine.endIndex {
            let ch = commandLine[index]
            if escaped {
                word.append(ch)
                escaped = false
                index = commandLine.index(after: index)
                continue
            }
            if ch == "\\", quote != "'" {
                escaped = true
                index = commandLine.index(after: index)
                continue
            }
            if let activeQuote = quote {
                if ch == activeQuote { quote = nil } else { word.append(ch) }
                index = commandLine.index(after: index)
                continue
            }
            if ch == "'" || ch == "\"" || ch == "`" {
                quote = ch
                index = commandLine.index(after: index)
                continue
            }
            if ch.isWhitespace {
                flushWord()
                index = commandLine.index(after: index)
                continue
            }
            if ch == ";" || ch == "|" || ch == "&" || ch == "(" || ch == ")" {
                flushWord()
                let next = commandLine.index(after: index)
                var op = String(ch)
                if next < commandLine.endIndex, commandLine[next] == ch, ch != "(", ch != ")" {
                    op.append(ch)
                    index = next
                }
                result.append(.control(op))
                index = commandLine.index(after: index)
                continue
            }
            word.append(ch)
            index = commandLine.index(after: index)
        }
        if escaped { word.append("\\") }
        flushWord()
        return result
    }

    static func isCompound(commandLine: String) -> Bool {
        lexemes(in: commandLine).contains { lexeme in
            if case .control = lexeme { return true }
            return false
        }
    }

    static func resolve(commandLine: String) -> TerminalProgramResolution? {
        guard let invocation = primaryInvocation(in: commandLine) else { return nil }
        return resolve(invocation: invocation)
    }

    static func primaryInvocation(in commandLine: String) -> [String]? {
        var commands: [[String]] = [[]]
        for lexeme in lexemes(in: commandLine) {
            switch lexeme {
            case .word(let word): commands[commands.count - 1].append(word)
            case .control: commands.append([])
            }
        }
        let nonempty = commands.map { $0.filter { !$0.isEmpty } }.filter { !$0.isEmpty }
        guard let first = nonempty.first else { return nil }
        let firstExecutable = first.drop(while: isAssignment).first.map { normalize($0) }
        if ["cd", "pushd"].contains(firstExecutable ?? ""), let next = nonempty.dropFirst().first {
            return next
        }
        return first
    }

    static func resolve(invocation original: [String]) -> TerminalProgramResolution? {
        var words = original
        while let first = words.first, isAssignment(first) { words.removeFirst() }
        guard !words.isEmpty else { return nil }
        var index = 0
        var wrappers = 0
        while index < words.count, wrappers < 8 {
            wrappers += 1
            let executable = normalize(words[index])
            switch executable {
            case "command", "builtin", "exec", "nohup":
                index += 1
                while index < words.count, words[index].hasPrefix("-") { index += 1 }
            case "time":
                index += 1
                if index < words.count, words[index] == "-p" { index += 1 }
            case "sudo":
                index += 1
                while index < words.count {
                    let token = words[index]
                    if ["-u", "-g", "-h", "-p", "-C", "-T"].contains(token) { index += 2 }
                    else if token.hasPrefix("-") { index += 1 }
                    else if isAssignment(token) { index += 1 }
                    else { break }
                }
            case "env":
                index += 1
                while index < words.count {
                    let token = words[index]
                    if ["-u", "-C", "-S"].contains(token) { index += 2 }
                    else if token.hasPrefix("-") { index += 1 }
                    else if isAssignment(token) { index += 1 }
                    else { break }
                }
            case "nice":
                index += 1
                if index < words.count, words[index] == "-n" { index += 2 }
                else if index < words.count, words[index].hasPrefix("-") { index += 1 }
            case "npx", "bunx":
                return resolveNpmLauncher(Array(words.dropFirst(index + 1))) ?? fallbackDirect(words, index: index)
            case "pnpm":
                if index + 1 < words.count, words[index + 1] == "dlx" {
                    return resolveNpmLauncher(Array(words.dropFirst(index + 2))) ?? fallbackDirect(words, index: index)
                }
                return lookup(words[index], source: .executable(words[index]))
            case "uvx":
                return resolvePythonLauncher(Array(words.dropFirst(index + 1))) ?? fallbackDirect(words, index: index)
            case "pipx":
                if index + 1 < words.count, words[index + 1] == "run" {
                    return resolvePythonLauncher(Array(words.dropFirst(index + 2))) ?? fallbackDirect(words, index: index)
                }
                return lookup(words[index], source: .executable(words[index]))
            case "gh":
                if index + 1 < words.count, normalize(words[index + 1]) == "copilot",
                   let copilot = program(forExecutable: "copilot") {
                    return TerminalProgramResolution(program: copilot, source: .executable("gh copilot"))
                }
                return lookup(words[index], source: .executable(words[index]))
            case "node", "bun", "python", "python3", "ruby":
                if let script = firstScriptArgument(after: index, in: words), let found = program(forExecutable: script) {
                    return TerminalProgramResolution(program: found, source: .processArguments)
                }
                return lookup(words[index], source: .executable(words[index]))
            default:
                return lookup(words[index], source: .executable(words[index]))
            }
            guard index < words.count else { return nil }
        }
        guard index < words.count else { return nil }
        return lookup(words[index], source: .executable(words[index]))
    }

    private static func fallbackDirect(_ words: [String], index: Int) -> TerminalProgramResolution? {
        lookup(words[index], source: .executable(words[index]))
    }

    private static func lookup(_ token: String, source: TerminalProgramResolution.Source) -> TerminalProgramResolution? {
        guard let program = program(forExecutable: token) else { return nil }
        return TerminalProgramResolution(program: program, source: source)
    }

    private static func firstScriptArgument(after index: Int, in words: [String]) -> String? {
        guard index + 1 < words.count else { return nil }
        for word in words[(index + 1)...] {
            if word == "--" { continue }
            if word.hasPrefix("-") { continue }
            return word
        }
        return nil
    }

    private static func resolveNpmLauncher(_ args: [String]) -> TerminalProgramResolution? {
        var positional: [String] = []
        var packages: [String] = []
        var index = 0
        let optionsWithValues: Set<String> = ["--package", "--registry", "--cache", "--userconfig", "--spec"]
        while index < args.count {
            let token = args[index]
            if token == "--" {
                positional.append(contentsOf: args.dropFirst(index + 1))
                break
            }
            if token == "--package" || token == "-p" {
                if index + 1 < args.count { packages.append(args[index + 1]) }
                index += 2
                continue
            }
            if token.hasPrefix("--package=") {
                packages.append(String(token.dropFirst("--package=".count)))
                index += 1
                continue
            }
            if optionsWithValues.contains(token) {
                index += 2
                continue
            }
            if token.hasPrefix("-") {
                index += 1
                continue
            }
            positional.append(token)
            index += 1
        }
        if packages.isEmpty {
            for candidate in positional {
                if let found = program(forPackage: candidate) {
                    return TerminalProgramResolution(program: found, source: .package(packageName(fromSpec: candidate)))
                }
            }
        }
        if let command = positional.first, let direct = program(forExecutable: command) {
            return TerminalProgramResolution(program: direct, source: .executable(command))
        }
        for candidate in positional + packages {
            if let found = program(forPackage: candidate) {
                return TerminalProgramResolution(program: found, source: .package(packageName(fromSpec: candidate)))
            }
        }
        return nil
    }

    private static func resolvePythonLauncher(_ args: [String]) -> TerminalProgramResolution? {
        var positional: [String] = []
        var fromPackages: [String] = []
        var index = 0
        while index < args.count {
            let token = args[index]
            if token == "--" {
                positional.append(contentsOf: args.dropFirst(index + 1))
                break
            }
            if token == "--from" || token == "--spec" {
                if index + 1 < args.count { fromPackages.append(args[index + 1]) }
                index += 2
                continue
            }
            if token.hasPrefix("--from=") {
                fromPackages.append(String(token.dropFirst("--from=".count)))
                index += 1
                continue
            }
            if token.hasPrefix("-") {
                index += 1
                continue
            }
            positional.append(token)
            index += 1
        }
        if fromPackages.isEmpty {
            for candidate in positional {
                if let found = program(forPackage: candidate) {
                    return TerminalProgramResolution(program: found, source: .package(packageName(fromSpec: candidate)))
                }
            }
        }
        if let executable = positional.first, let direct = program(forExecutable: executable) {
            return TerminalProgramResolution(program: direct, source: .executable(executable))
        }
        for candidate in positional + fromPackages {
            if let found = program(forPackage: candidate) {
                return TerminalProgramResolution(program: found, source: .package(packageName(fromSpec: candidate)))
            }
        }
        return nil
    }
}
