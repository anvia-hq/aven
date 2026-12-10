import Foundation

/// What the thread's Overview shows and which parts it leaves out (PRD v0.2 F-15). Pure.
enum ThreadOverview {
    /// "sonnet-5.5 · Medium effort", or the model alone.
    static func modelText(model: String?, effort: String?) -> String? {
        guard let model, !model.isEmpty else { return nil }
        guard let effort, !effort.isEmpty else { return model }
        return "\(model) · \(effort.prefix(1).uppercased() + effort.dropFirst()) effort"
    }

    /// The context meter needs a known window.
    static func showsContext(_ context: ContextUsage) -> Bool { context.windowTokens > 0 }

    /// Token usage is left out until a model call has counted any.
    static func showsUsage(_ usage: TokenUsage) -> Bool {
        usage.input + usage.output + usage.cacheRead + usage.cacheWrite + usage.uncached > 0
    }
}
