import AppIntents

// Compiled into both the app and the widgets. A LiveActivityIntent always runs in the app, even when it's
// started from a widget, so only the app ever changes the household.

/// Ticks a task or a shopping item off, from a widget.
struct TickIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick off"
    static let isDiscoverable = false
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Item") var record: String

    init() {}
    init(_ item: Snapshot.Item) { record = item.record.uuidString }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        guard let home = AppModel.shared.savedHome() else { throw AppModel.Problem.notOpen }
        if let id = UUID(uuidString: record) { home.tick(id) }
        await AppModel.shared.finishChange()
        #endif
        return .result()
    }
}

/// Opens the app ready to add something, from Control Center or the Lock Screen.
struct OpenAddIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open Bayti to add something"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Kind") var kind: String

    init() {}
    init(_ kind: String) { self.kind = kind }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGETS
        if let home = AppModel.shared.savedHome(), let kind = AddKind(rawValue: kind), home.role.canEdit, AddKind.allowed(for: home.role).contains(kind) {
            Navigator.shared.editing = .add(kind)
        }
        #endif
        return .result()
    }
}
