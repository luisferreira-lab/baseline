import AppIntents

// Ações do app Atalhos e da Siri. Os textos em português estão em Resources/pt-BR.lproj.

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start focus session"
    static let description = IntentDescription("Starts a new focus session with the length you choose.")

    @Parameter(title: "Minutes", default: 50, inclusiveRange: (1, 240))
    var minutes: Int

    static var parameterSummary: some ParameterSummary { Summary("Focus for \(\.$minutes) minutes") }

    func perform() async throws -> some IntentResult {
        Shared.changeFocus { $0.start(minutes: minutes) }
        return .result()
    }
}

struct ResetFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Reset focus"
    static let description = IntentDescription("Stops the focus timer and returns it to the start.")

    func perform() async throws -> some IntentResult {
        Shared.changeFocus { $0.reset() }
        return .result()
    }
}

enum AmbientSound: String, AppEnum {
    case chuva, mar, fogo, vento

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ambient sound"
    static let caseDisplayRepresentations: [AmbientSound: DisplayRepresentation] = [
        .chuva: "Rain", .mar: "Sea", .fogo: "Campfire", .vento: "Wind"
    ]
}

struct PlaySoundIntent: AppIntent {
    static let title: LocalizedStringResource = "Play ambient sound"
    static let description = IntentDescription("Plays rain, sea, campfire or wind.")

    @Parameter(title: "Sound", default: .chuva)
    var sound: AmbientSound

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$sound)") }

    @MainActor func perform() async throws -> some IntentResult {
        if let store = AppDelegate.current, let item = store.items.first(where: { $0.kind == "sons" }) {
            store.set(item.id, option: "som", to: sound.rawValue)
        }
        SoundPlayer.shared.play(sound.rawValue)
        return .result()
    }
}

struct StopSoundIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop ambient sound"
    static let description = IntentDescription("Stops the sound that is playing.")

    @MainActor func perform() async throws -> some IntentResult {
        if SoundPlayer.shared.playing { SoundPlayer.shared.toggle() }
        return .result()
    }
}

struct NextFaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Change clock face"
    static let description = IntentDescription("Moves the clock to the next face.")

    @MainActor func perform() async throws -> some IntentResult {
        if let store = AppDelegate.current, let clock = store.items.first(where: { $0.kind == "relogio" }) {
            ClockWidget.next(clock, store)
        }
        return .result()
    }
}

struct BaselineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocusIntent(), phrases: ["Start focus in \(.applicationName)"],
                    shortTitle: "Start focus session", systemImageName: "timer")
        AppShortcut(intent: ToggleFocusIntent(), phrases: ["Pause focus in \(.applicationName)"],
                    shortTitle: "Start or pause focus", systemImageName: "playpause")
        AppShortcut(intent: PlaySoundIntent(), phrases: ["Play ambient sound in \(.applicationName)"],
                    shortTitle: "Play ambient sound", systemImageName: "waveform")
        AppShortcut(intent: StopSoundIntent(), phrases: ["Stop the sound in \(.applicationName)"],
                    shortTitle: "Stop ambient sound", systemImageName: "stop")
        AppShortcut(intent: NextFaceIntent(), phrases: ["Change the clock face in \(.applicationName)"],
                    shortTitle: "Change clock face", systemImageName: "clock")
    }
}
