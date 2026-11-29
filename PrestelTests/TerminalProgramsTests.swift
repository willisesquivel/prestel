import AppKit
import Foundation
import Testing
@testable import Prestel

@Suite(.serialized)
struct TerminalProgramsTests {
    private func program(_ command: String) -> TerminalProgram? {
        TerminalProgramRegistry.resolve(commandLine: command)?.program
    }

    @Test func directNamesPathsAndExactAliases() {
        #expect(program("claude")?.id == "claude")
        #expect(program("/opt/homebrew/bin/claude")?.id == "claude")
        #expect(program("nvim")?.id == "neovim")
        #expect(program("hx")?.id == "helix")
        #expect(program("kilo")?.id == "kilocode")
        #expect(program("cursor-agent")?.id == "cursor-agent")
        #expect(program("agy")?.id == "antigravity")
        #expect(program("amp")?.id == "amp")
        #expect(program("goose")?.id == "goose")
        #expect(program("qwen")?.id == "qwen")
        #expect(program("kimi")?.id == "kimi")
        #expect(program("openhands")?.id == "openhands")
        #expect(program("grok")?.id == "grok")
        #expect(program("vibe")?.id == "mistral-vibe")
    }

    @Test func environmentAssignmentsAndWrappersNormalize() {
        #expect(program("FOO=bar claude")?.id == "claude")
        #expect(program("sudo claude")?.id == "claude")
        #expect(program("sudo -u root claude")?.id == "claude")
        #expect(program("command claude")?.id == "claude")
        #expect(program("time claude")?.id == "claude")
        #expect(program("env X=1 claude")?.id == "claude")
        #expect(program("nohup env FOO=bar sudo claude")?.id == "claude")
    }

    @Test func simpleCompoundsAndQuotingUseTheMeaningfulCommand() {
        #expect(program("cd project && claude")?.id == "claude")
        #expect(program("cd 'project dir' && opencode")?.id == "opencode")
        #expect(program("printf 'a;b'") == nil)
        #expect(program("echo 'not nvim'") == nil)
        #expect(TerminalProgramRegistry.isCompound(commandLine: "cd project && claude"))
        #expect(!TerminalProgramRegistry.isCompound(commandLine: "printf 'a;b'"))
    }

    @Test func npmPackageLaunchersResolvePackageAliases() {
        #expect(program("npx @anthropic-ai/claude-code")?.id == "claude")
        #expect(program("npx -y @anthropic-ai/claude-code@latest")?.id == "claude")
        #expect(program("bunx @openai/codex")?.id == "codex")
        #expect(program("pnpm dlx opencode-ai")?.id == "opencode")
        #expect(program("npx --package @google/gemini-cli gemini")?.id == "gemini")
        #expect(program("npx --package=@kilocode/cli kilo")?.id == "kilocode")
        #expect(program("npx @ampcode/cli")?.id == "amp")
        #expect(program("npx @qwen-code/qwen-code")?.id == "qwen")
        #expect(program("pnpm dlx @moonshot-ai/kimi-code")?.id == "kimi")
        #expect(program("bunx @aaif/goose-acp")?.id == "goose")
    }

    @Test func pythonPackageLaunchersResolvePackagesAndExecutables() {
        #expect(program("uvx aider-chat")?.id == "aider")
        #expect(program("uvx --from aider-chat aider")?.id == "aider")
        #expect(program("pipx run aider-chat")?.id == "aider")
        #expect(program("pipx run --spec aider-chat aider")?.id == "aider")
        #expect(program("uvx mistral-vibe")?.id == "mistral-vibe")
        #expect(program("uvx openhands")?.id == "openhands")
    }

    @Test func runtimeWrapperArgumentsResolveScripts() {
        #expect(program("node /Users/me/.claude/local/node_modules/.bin/claude")?.id == "claude")
        #expect(program("bun /opt/tools/bin/opencode")?.id == "opencode")
    }

    @Test func unknownCommandsFallBackToNoProgram() {
        #expect(program("ls") == nil)
        #expect(program("pwd") == nil)
        #expect(program("definitely-not-a-real-command") == nil)
        #expect(program("less") == nil)
        #expect(program("man") == nil)
        #expect(program("env") == nil)
    }

    @Test func registryCoversRequiredProgramsWithDistinctIcons() {
        let required = [
            "claude", "codex", "devin", "antigravity", "opencode", "cline", "commandcode",
            "kilocode", "aider", "gemini", "copilot", "cursor-agent", "neovim", "git",
            "node", "docker", "postgresql", "htop", "curl"
        ]
        for id in required {
            #expect(TerminalProgramRegistry.programs.contains { $0.id == id }, "missing \(id)")
        }
        #expect(TerminalProgramRegistry.program(forExecutable: "claude")?.icon != .terminal)
        #expect(TerminalProgramRegistry.program(forExecutable: "agy")?.icon != .terminal)
        #expect(TerminalProgramRegistry.program(forExecutable: "devin")?.icon != .terminal)
        #expect(TerminalProgramRegistry.program(forExecutable: "opencode")?.icon != .terminal)
    }

    @Test func idleTerminalUsesTheFilledAppleTerminalSymbol() {
        #expect(TerminalProgramIcon.terminal == .sfSymbol("apple.terminal.fill"))
        #expect(NSImage(systemSymbolName: "apple.terminal.fill", accessibilityDescription: nil) != nil)
    }

    @Test func exactVectorIconsLoadFromTheCatalog() {
        for key in ["prestel", "claude", "codex", "devin", "antigravity", "opencode", "cline", "commandcode", "kilocode", "amp", "goose", "qwen", "kimi", "openhands", "grok", "lazygit", "aws", "azure"] {
            #expect(TerminalProgramIconCatalog.image(for: key) != nil, "missing \(key)")
        }
    }

    @Test func packageSpecsStripVersions() {
        #expect(TerminalProgramRegistry.packageName(fromSpec: "@scope/tool@1.2.3") == "@scope/tool")
        #expect(TerminalProgramRegistry.packageName(fromSpec: "tool@1.2.3") == "tool")
        #expect(TerminalProgramRegistry.packageName(fromSpec: "tool") == "tool")
    }

    @MainActor
    @Test func activeProgramClearsWhenTheCommandEnds() {
        let session = TerminalSession(descriptor: TabDescriptor(id: UUID(), kind: .terminal, title: "Test", directory: "/tmp", customTitle: nil), initialState: .running)
        session.handle(.commandStart(commandLine: "claude"), at: Date())
        #expect(session.activeProgram?.id == "claude")
        session.handle(.commandEnd(exitCode: 0), at: Date())
        #expect(session.activeProgram == nil)
    }

    @MainActor
    @Test func transientProgramsWaitOutTheFlickerWindow() async throws {
        let session = TerminalSession(descriptor: TabDescriptor(id: UUID(), kind: .terminal, title: "Test", directory: "/tmp", customTitle: nil), initialState: .running)
        session.handle(.commandStart(commandLine: "git status"), at: Date())
        #expect(session.activeProgram == nil)
        try await Task.sleep(for: .milliseconds(520))
        #expect(session.activeProgram?.id == "git")
    }

    @MainActor
    @Test func quickTransientCommandsNeverShowAnIcon() async throws {
        let session = TerminalSession(descriptor: TabDescriptor(id: UUID(), kind: .terminal, title: "Test", directory: "/tmp", customTitle: nil), initialState: .running)
        session.handle(.commandStart(commandLine: "git status"), at: Date())
        try await Task.sleep(for: .milliseconds(80))
        session.handle(.commandEnd(exitCode: 0), at: Date())
        try await Task.sleep(for: .milliseconds(480))
        #expect(session.activeProgram == nil)
    }

    @Test func processArgumentsCanBeInspected() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["5"]
        try process.run()
        defer { process.terminate() }
        let deadline = Date().addingTimeInterval(1)
        var arguments: [String]?
        while Date() < deadline, arguments == nil {
            arguments = ProcessInspection.arguments(pid: process.processIdentifier)
            Thread.sleep(forTimeInterval: 0.02)
        }
        #expect(arguments?.first == "/bin/sleep")
        #expect(arguments?.dropFirst().first == "5")
    }

    @MainActor
    @Test func newPromptClearsTheActiveProgram() {
        let session = TerminalSession(descriptor: TabDescriptor(id: UUID(), kind: .terminal, title: "Test", directory: "/tmp", customTitle: nil), initialState: .running)
        session.handle(.commandStart(commandLine: "nvim"), at: Date())
        #expect(session.activeProgram?.id == "neovim")
        session.handle(.promptStart, at: Date())
        #expect(session.activeProgram == nil)
    }
}
