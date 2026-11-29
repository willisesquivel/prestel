import Foundation
import FoundationModels

/// Drafts commit messages with the on-device model that ships with macOS.
/// There is nothing to install, no account, and no setting.
enum CommitMessageGenerator {
    /// The on-device context window is small, so the evidence is trimmed to fit
    /// instead of being summarized by extra model passes.
    static let evidenceCharacters = 7_000

    static func unavailableReason() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            if SystemLanguageModel.default.supportsLocale() { return nil }
            return "The on-device model does not support the current language."
        case .unavailable(.deviceNotEligible):
            return "Drafting needs a Mac with Apple Silicon."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings to draft a commit message."
        case .unavailable(.modelNotReady):
            return "The on-device model is still downloading."
        @unknown default:
            return "The on-device model is not available."
        }
    }

    /// Loads the model ahead of the first Draft so the first draft is not slower
    /// than the rest.
    static func prewarm() {
        guard unavailableReason() == nil else { return }
        LanguageModelSession(instructions: CommitMessagePrompt.instructions).prewarm()
    }

    /// Writes the message, calling `onPartial` with the text so far as the model
    /// produces it. The return value is the finished, validated message.
    ///
    /// This should always produce a draft. If the model overflows its context or
    /// declines the content, it tries again with less of the diff, down to just
    /// the file list.
    static func subject(
        repository: String,
        branch: String,
        files: [ChangedFile],
        generated: [ChangedFile] = [],
        diff: String,
        recentSubjects: [String],
        stagedOnly: Bool = false,
        onPartial: @MainActor @Sendable (String) -> Void = { _ in }
    ) async throws -> String {
        if let reason = unavailableReason() { throw CommitNameError.unavailable(reason) }

        let instructionTokens = await cachedInstructionTokenCount()
        return try await generate(
            repository: repository,
            branch: branch,
            files: files,
            generated: generated,
            diff: diff,
            recentSubjects: recentSubjects,
            stagedOnly: stagedOnly,
            fitsContext: { prompt, bulletLimit in
                await fitsContextWindow(prompt: prompt, bulletLimit: bulletLimit, instructionTokens: instructionTokens)
            },
            runAttempt: { prompt, bulletLimit, subjectStyle in
                try await draft(
                    prompt,
                    bulletLimit: bulletLimit,
                    subjectStyle: subjectStyle,
                    onPartial: onPartial
                )
            }
        )
    }

    static func generate(
        repository: String,
        branch: String,
        files: [ChangedFile],
        generated: [ChangedFile] = [],
        diff: String,
        recentSubjects: [String],
        stagedOnly: Bool = false,
        fitsContext: (String, Int) async -> Bool = { _, _ in true },
        runAttempt: (String, Int, CommitMessagePrompt.SubjectStyle) async throws -> String
    ) async throws -> String {
        let attempts: [(diffBudget: Int, maxFiles: Int)] = [
            (evidenceCharacters, CommitMessagePrompt.maxListedFiles),
            (4_500, CommitMessagePrompt.maxListedFiles),
            (2_500, CommitMessagePrompt.maxListedFiles),
            (1_000, CommitMessagePrompt.maxListedFiles),
            (500, CommitMessagePrompt.maxListedFiles),
            (0, CommitMessagePrompt.maxListedFiles),
            (0, 10)
        ]

        var lastFailure = CommitNameError.tooLarge
        var prompt = ""
        var message = ""
        var bulletLimit = 0
        var lastTriedPrompt: String?
        var lastTriedBulletLimit: Int?
        let subjectStyle = CommitMessagePrompt.subjectStyle(from: recentSubjects)

        for (index, plan) in attempts.enumerated() {
            try Task.checkCancellation()
            let fittedDiff = plan.diffBudget > 0 ? CommitDigest.fit(diff, budget: plan.diffBudget) : ""
            let attemptBulletLimit = CommitMessagePrompt.bulletLimit(
                forFileCount: files.count,
                hasMeaningfulDiff: CommitDigest.hasMeaningfulDiff(fittedDiff)
            )
            let attempt = CommitMessagePrompt.body(
                repository: repository,
                branch: branch,
                files: files,
                generated: generated,
                diff: fittedDiff,
                recentSubjects: recentSubjects,
                stagedOnly: stagedOnly,
                maxListedFiles: plan.maxFiles
            )
            if attempt == lastTriedPrompt && attemptBulletLimit == lastTriedBulletLimit {
                continue
            }
            let isLastAttempt = index == attempts.count - 1
            if !isLastAttempt, !(await fitsContext(attempt, attemptBulletLimit)) {
                lastFailure = .tooLarge
                continue
            }
            lastTriedPrompt = attempt
            lastTriedBulletLimit = attemptBulletLimit
            do {
                message = try await runAttempt(attempt, attemptBulletLimit, subjectStyle)
                prompt = attempt
                bulletLimit = attemptBulletLimit
                break
            } catch {
                let mapped = mappedError(error)
                if let failure = mapped as? CommitNameError, failure == .tooLarge || failure == .declined {
                    lastFailure = failure
                } else {
                    throw mapped
                }
            }
        }
        if prompt.isEmpty { throw lastFailure }

        if CommitMessage.isWeak(CommitMessage.subjectLine(message)) {
            let weakNote = """
                A previous draft was too vague: \(CommitMessage.subjectLine(message))
                Make the subject specific, using only facts supported by the changes.
                """
            let retryPrompt = "\(prompt)\n\n\(weakNote)"
            do {
                if await fitsContext(retryPrompt, bulletLimit) {
                    message = try await runAttempt(retryPrompt, bulletLimit, subjectStyle)
                } else {
                    throw CommitNameError.tooLarge
                }
            } catch {
                let mapped = mappedError(error)
                guard let failure = mapped as? CommitNameError, failure == .tooLarge || failure == .declined else {
                    throw mapped
                }
                let compactPrompt = CommitMessagePrompt.body(
                    repository: repository,
                    branch: branch,
                    files: files,
                    generated: generated,
                    diff: "",
                    recentSubjects: recentSubjects,
                    stagedOnly: stagedOnly,
                    maxListedFiles: 10
                ) + "\n\n" + weakNote
                do {
                    message = try await runAttempt(compactPrompt, 0, subjectStyle)
                } catch {
                    let retryMapped = mappedError(error)
                    guard let retryFailure = retryMapped as? CommitNameError,
                          retryFailure == .tooLarge || retryFailure == .declined else {
                        throw retryMapped
                    }
                }
            }
        }
        try Task.checkCancellation()
        let subject = CommitMessage.subjectLine(message)
        if subject.isEmpty { throw CommitNameError.empty }
        if CommitMessage.isWeak(subject) { throw CommitNameError.vague }
        return message
    }

    static func mappedError(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if #available(macOS 27.0, *) {
            if let lmError = error as? LanguageModelError {
                switch lmError {
                case .contextSizeExceeded:
                    return CommitNameError.tooLarge
                case .guardrailViolation, .refusal:
                    return CommitNameError.declined
                case .unsupportedLanguageOrLocale:
                    return CommitNameError.unavailable("The on-device model does not support the current language.")
                case .rateLimited:
                    return CommitNameError.unavailable("The on-device model is busy. Try again in a moment.")
                case .timeout:
                    return CommitNameError.unavailable("Drafting timed out. Try again.")
                default:
                    return error
                }
            }
            if let modelError = error as? SystemLanguageModel.Error {
                switch modelError {
                case .assetsUnavailable:
                    return CommitNameError.unavailable("The on-device model is still downloading.")
                @unknown default:
                    return error
                }
            }
        }
        if let genError = error as? LanguageModelSession.GenerationError {
            switch genError {
            case .exceededContextWindowSize:
                return CommitNameError.tooLarge
            case .guardrailViolation, .refusal:
                return CommitNameError.declined
            case .assetsUnavailable:
                return CommitNameError.unavailable("The on-device model is still downloading.")
            case .unsupportedLanguageOrLocale:
                return CommitNameError.unavailable("The on-device model does not support the current language.")
            case .rateLimited:
                return CommitNameError.unavailable("The on-device model is busy. Try again in a moment.")
            default:
                return error
            }
        }
        return error
    }

    private static func cachedInstructionTokenCount() async -> Int? {
        guard #available(macOS 26.4, *) else { return nil }
        return try? await SystemLanguageModel.default.tokenCount(for: Instructions(CommitMessagePrompt.instructions))
    }

    private static func fitsContextWindow(prompt: String, bulletLimit: Int, instructionTokens: Int?) async -> Bool {
        guard #available(macOS 26.4, *) else { return true }
        let model = SystemLanguageModel.default
        let contextSize = model.contextSize
        guard contextSize > 0 else { return true }
        let reservedResponse = bulletLimit <= 0 ? 160 : 450
        let formattingMargin = 128
        do {
            let instructionsCount: Int
            if let instructionTokens {
                instructionsCount = instructionTokens
            } else {
                instructionsCount = try await model.tokenCount(for: Instructions(CommitMessagePrompt.instructions))
            }
            async let schemaTokens = model.tokenCount(for: generationSchema(for: bulletLimit))
            async let promptTokens = model.tokenCount(for: Prompt(prompt))
            let total = try await instructionsCount + schemaTokens + promptTokens + reservedResponse + formattingMargin
            return total <= contextSize
        } catch {
            return true
        }
    }

    private static func generationSchema(for bulletLimit: Int) -> GenerationSchema {
        switch bulletLimit {
        case ...0: CommitSubjectOnlyDraft.generationSchema
        case 1, 2: CommitDraft2.generationSchema
        case 3: CommitDraft3.generationSchema
        case 4: CommitDraft4.generationSchema
        default: CommitDraft5.generationSchema
        }
    }

    private static func draft(
        _ prompt: String,
        bulletLimit: Int,
        subjectStyle: CommitMessagePrompt.SubjectStyle,
        onPartial: @MainActor @Sendable (String) -> Void
    ) async throws -> String {
        let session = LanguageModelSession(instructions: CommitMessagePrompt.instructions)
        let options = GenerationOptions(temperature: 0.2, maximumResponseTokens: bulletLimit <= 0 ? 150 : 600)
        var message = ""

        func publish(subject: String?, bullets: [String]?) async {
            message = CommitMessage.composed(
                subject: subject ?? "",
                bullets: bulletLimit > 0 ? (bullets ?? []) : [],
                style: subjectStyle,
                maxBullets: bulletLimit
            )
            if CommitMessage.isSafeToShow(partialSubject: CommitMessage.subjectLine(message)) {
                await onPartial(message)
            }
        }

        do {
            // Fields arrive in declaration order: key changes first so the subject
            // synthesizes every distinct part of the commit, then the subject line.
            switch bulletLimit {
            case ...0:
                for try await snapshot in session.streamResponse(to: prompt, generating: CommitSubjectOnlyDraft.self, options: options) {
                    await publish(subject: snapshot.content.subject, bullets: nil)
                }
            case 1, 2:
                for try await snapshot in session.streamResponse(to: prompt, generating: CommitDraft2.self, options: options) {
                    await publish(subject: snapshot.content.subject, bullets: snapshot.content.bullets)
                }
            case 3:
                for try await snapshot in session.streamResponse(to: prompt, generating: CommitDraft3.self, options: options) {
                    await publish(subject: snapshot.content.subject, bullets: snapshot.content.bullets)
                }
            case 4:
                for try await snapshot in session.streamResponse(to: prompt, generating: CommitDraft4.self, options: options) {
                    await publish(subject: snapshot.content.subject, bullets: snapshot.content.bullets)
                }
            default:
                for try await snapshot in session.streamResponse(to: prompt, generating: CommitDraft5.self, options: options) {
                    await publish(subject: snapshot.content.subject, bullets: snapshot.content.bullets)
                }
            }
            return message
        } catch {
            throw mappedError(error)
        }
    }
}

enum CommitNameError: Error, Equatable {
    case unavailable(String)
    case empty
    case vague
    case tooLarge
    /// The model's content safety check refused this text.
    case declined
}

// Field descriptions are plain labels on purpose: the on-device model copies
// constraint wording into the field ("at most 72 characters"). The rules are in
// `CommitMessagePrompt.instructions`.
@Generable
private struct CommitSubjectOnlyDraft {
    @Guide(description: "The commit subject line")
    var subject: String
}

@Generable
private struct CommitDraft2 {
    @Guide(description: "Key changes", .maximumCount(2))
    var bullets: [String]

    @Guide(description: "The commit subject line")
    var subject: String
}

@Generable
private struct CommitDraft3 {
    @Guide(description: "Key changes", .maximumCount(3))
    var bullets: [String]

    @Guide(description: "The commit subject line")
    var subject: String
}

@Generable
private struct CommitDraft4 {
    @Guide(description: "Key changes", .maximumCount(4))
    var bullets: [String]

    @Guide(description: "The commit subject line")
    var subject: String
}

@Generable
private struct CommitDraft5 {
    @Guide(description: "Key changes", .maximumCount(5))
    var bullets: [String]

    @Guide(description: "The commit subject line")
    var subject: String
}
