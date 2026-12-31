import Foundation

/// An AI the app can ask. The raw values are the ones `cleanUpWith` kept, so an old pick reads straight in.
package enum AIEngine: String, CaseIterable, Sendable {
    /// Claude, with the Claude plan, through Claude Code.
    case plan
    /// ChatGPT, with the ChatGPT plan, through Codex.
    case chatgpt
    /// Ollama, on this Mac.
    case ollama
    /// Apple's AI, on this Mac. Never picked: only used when nothing else is there.
    case mac
    /// Claude, with an API key.
    case claude

    /// The text of the transcript, or of the script, goes to a company's servers.
    package var sendsText: Bool { self == .plan || self == .chatgpt || self == .claude }

    /// Who is used, in this order, when nobody picked. The key is last because Anthropic charges it, and Scripts skip it unless it was picked.
    package static let order: [AIEngine] = [.plan, .chatgpt, .ollama, .claude]
}

/// A job that asks an AI, with a page of its own in Settings.
package enum AIFeature: String, CaseIterable, Sendable {
    case cleanUp, fillers, scripts

    package var title: String {
        switch self {
        case .cleanUp: return "Clean up"
        case .fillers: return "Fillers and repeats"
        case .scripts: return "Scripts"
        }
    }

    /// Who can do it. Ollama reads in small pieces and Apple's AI only answers short questions, so neither writes scripts.
    package var engines: Set<AIEngine> {
        self == .scripts ? [.plan, .chatgpt, .claude] : Set(AIEngine.allCases)
    }
}

/// Which AI each feature uses. Everything that asks an AI asks here first.
package enum AIRoute {
    package static let retryKey = "ai.planFallback"

    package static func fallbackEnabled(_ d: UserDefaults) -> Bool {
        d.object(forKey: retryKey) == nil || d.bool(forKey: retryKey)
    }

    /// Keep the keys already used by Claude Code and Codex. Jobs and the text features
    /// read the same values, including when one plan replaces the other after a limit.
    package static func planModel(_ engine: AIEngine, _ d: UserDefaults) -> String? {
        guard engine == .plan || engine == .chatgpt, let key = oldModelKey(engine),
              let value = d.string(forKey: key), !value.isEmpty else { return nil }
        return engine == .plan && !ClaudeCode.models.contains(value) ? nil : value
    }

    package static func setPlanModel(_ value: String, _ engine: AIEngine, _ d: UserDefaults) {
        guard engine == .plan || engine == .chatgpt, let key = oldModelKey(engine),
              !value.isEmpty, engine != .plan || ClaudeCode.models.contains(value) else { return }
        d.set(value, forKey: key)
    }

    package static func followPlan(_ plan: AIEngine, _ d: UserDefaults) {
        guard plan == .plan || plan == .chatgpt else { return }
        d.set(plan.rawValue, forKey: defaultKey)
        for feature in AIFeature.allCases {
            d.removeObject(forKey: engineKey(feature))
            d.removeObject(forKey: modelKey(feature, plan))
        }
    }

    package static func limited(_ message: String) -> Bool {
        let text = message.lowercased()
        return ["weekly limit", "usage limit", "out of usage credits", "quota exceeded", "rate limit exceeded", "hit your limit", "session limit"].contains { text.contains($0) }
    }

    package static func withBackup(_ primary: AIEngine, _ run: @escaping ClaudeCode.Run,
                                   _ d: UserDefaults, connected: Set<AIEngine>?,
                                   make: (AIEngine) -> ClaudeCode.Run?) -> ClaudeCode.Run {
        let other: AIEngine = primary == .plan ? .chatgpt : .plan
        guard primary == .plan || primary == .chatgpt, connected?.contains(other) == true,
              fallbackEnabled(d),
              let backup = make(other) else { return run }
        return { system, text, schema in
            do { return try await run(system, text, schema) }
            catch {
                try Task.checkCancellation()
                guard !(error is CancellationError), limited(error.localizedDescription) else { throw error }
                do { return try await backup(system, text, schema) }
                catch is CancellationError { throw CancellationError() }
                catch { throw Trouble("The first plan reached its limit. The other plan failed. " + error.localizedDescription) }
            }
        }
    }

    package static let defaultKey = "ai.default"
    /// Where the default was kept before there were pages.
    static let oldKey = "cleanUpWith"

    package static func engineKey(_ f: AIFeature) -> String { "ai.\(f.rawValue).engine" }
    package static func modelKey(_ f: AIFeature, _ e: AIEngine) -> String { "ai.\(f.rawValue).\(e.rawValue).model" }

    /// The model each engine used before models were picked for each feature.
    static func oldModelKey(_ e: AIEngine) -> String? {
        switch e {
        case .plan: return "claudeModel"
        case .claude: return "claudeKeyModel"
        case .chatgpt: return "codexModel"
        case .ollama: return "ollamaModel"
        case .mac: return nil
        }
    }

    /// The default the person picked. Apple's AI is never a pick, so an old pick of it reads as none.
    package static func pickedDefault(_ d: UserDefaults) -> AIEngine? {
        let raw = d.string(forKey: defaultKey) ?? d.string(forKey: oldKey)
        guard let e = raw.flatMap(AIEngine.init(rawValue:)), e != .mac else { return nil }
        return e
    }

    /// What the person picked for this feature. None: the default.
    package static func pick(_ f: AIFeature, _ d: UserDefaults) -> AIEngine? {
        guard let e = d.string(forKey: engineKey(f)).flatMap(AIEngine.init(rawValue:)), e != .mac else { return nil }
        return e
    }

    /// The default as this feature reads it. Scripts carry over only an old pick of the key, which is what they followed before: any other old pick was Clean up's alone.
    package static func defaultFor(_ f: AIFeature, _ d: UserDefaults) -> AIEngine? {
        guard f == .scripts, d.string(forKey: defaultKey) == nil else { return pickedDefault(d) }
        return d.string(forKey: oldKey) == AIEngine.claude.rawValue ? .claude : nil
    }

    /// The person chose this one for this feature: as the default or on its page.
    package static func isChosen(_ e: AIEngine, _ f: AIFeature, _ d: UserDefaults) -> Bool {
        defaultFor(f, d) == e || pick(f, d) == e
    }

    package enum Result: Equatable, Sendable {
        case use(AIEngine)
        /// The pick keeps the text on this Mac and isn't open. Nothing else is used in its place.
        case notOpen(AIEngine)
        /// Nothing that can do this is connected.
        case needsConnection

        /// The one to use, if there is one.
        package var engine: AIEngine? { if case let .use(e) = self { return e } else { return nil } }
    }

    /// Who does this feature. `connected` nil: not checked yet, so only a pick is trusted.
    package static func resolve(_ f: AIFeature, _ d: UserDefaults, connected: Set<AIEngine>?) -> Result {
        func there(_ e: AIEngine) -> Bool { connected?.contains(e) ?? true }
        for e in [pick(f, d), defaultFor(f, d)].compactMap({ $0 }) where f.engines.contains(e) {
            if there(e) { return .use(e) }
            if e == .ollama { return .notOpen(e) }
        }
        if let connected, let e = AIEngine.order.first(where: { f.engines.contains($0) && connected.contains($0) && ($0 != .claude || f != .scripts || isChosen(.claude, f, d)) }) {
            return .use(e)
        }
        return f.engines.contains(.mac) ? .use(.mac) : .needsConnection
    }

    /// The model this feature uses with this engine. nil: the engine's own.
    package static func model(_ f: AIFeature, _ e: AIEngine, _ d: UserDefaults) -> String? {
        if let own = d.string(forKey: modelKey(f, e)), !own.isEmpty { return own }
        if e == .plan || e == .chatgpt { return planModel(e, d) }
        guard let old = oldModelKey(e), let model = d.string(forKey: old), !model.isEmpty else { return nil }
        return model
    }
}
