import AppIntents

/// Usado pelo botão do widget e pelos Atalhos.
struct ToggleFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start or pause focus"
    static let description = IntentDescription("Starts the focus timer, or pauses it if it is running.")

    func perform() async throws -> some IntentResult {
        Shared.changeFocus { $0.toggle() }
        return .result()
    }
}
