import SwiftUI

/// Encaixe comum dos widgets. Para criar um segmento novo:
/// 1. escreva a View dele em um arquivo próprio;
/// 2. acrescente uma entrada em Catalog.all.
struct WidgetKind: Identifiable {
    let id: String
    let name: String
    var options: [WidgetOption] = []
    var actions: [WidgetAction] = []
    var hasTile = true
    let view: @MainActor (BarItem, BarStore) -> AnyView
}

struct WidgetAction: Identifiable {
    var id: String { name }
    let name: String
    let run: @MainActor (BarItem, BarStore) -> Void
}

struct WidgetOption: Identifiable {
    let id: String
    let name: String
    let choices: [Choice]

    struct Choice: Identifiable {
        let id: String
        let name: String
    }

    /// Valor escolhido, ou o primeiro da lista quando nada foi escolhido.
    func value(in item: BarItem) -> String {
        if let v = item.options[id], choices.contains(where: { $0.id == v }) { return v }
        return choices[0].id
    }
}

@MainActor
enum Catalog {
    static let all: [WidgetKind] = [
        WidgetKind(id: "relogio", name: tr("Relógio", "Clock"), options: [ClockWidget.style, ClockWidget.tint],
                   view: { i, _ in AnyView(ClockWidget(item: i)) }),
        WidgetKind(id: "clima", name: tr("Clima", "Weather"), options: [WeatherWidget.unit],
                   actions: [WidgetAction(name: tr("Escolher cidade…", "Choose city…")) { WeatherWidget.choose($0, $1) }],
                   view: { i, s in AnyView(WeatherWidget(item: i, store: s)) }),
        WidgetKind(id: "dias", name: tr("Faixa de dias", "Day strip"), view: { _, _ in AnyView(DaysWidget()) }),
        WidgetKind(id: "agenda", name: tr("Agenda de hoje", "Today's agenda"), view: { _, _ in AnyView(AgendaWidget()) }),
        WidgetKind(id: "foco", name: tr("Timer de foco", "Focus timer"), options: [FocusWidget.length],
                   actions: [WidgetAction(name: tr("Zerar timer", "Reset timer")) { _, _ in FocusTimer.shared.reset() }],
                   view: { i, _ in AnyView(FocusWidget(item: i)) }),
        WidgetKind(id: "sons", name: tr("Sons ambiente", "Ambient sound"), options: [SoundWidget.sound, SoundWidget.volume],
                   view: { i, s in AnyView(SoundWidget(item: i, store: s)) }),
        WidgetKind(id: "musica", name: tr("Tocando agora", "Now playing"), view: { _, _ in AnyView(MusicWidget()) }),
        metric(.cpu, "CPU"), metric(.ram, tr("Memória RAM", "Memory")), metric(.gpu, "GPU"), metric(.temp, tr("Temperatura", "Temperature")),
        WidgetKind(id: "rede", name: tr("Rede", "Network"), view: { _, _ in AnyView(NetworkWidget()) }),
        WidgetKind(id: "proc", name: tr("Apps que mais consomem", "Top apps"), options: [TopAppsWidget.order],
                   view: { i, _ in AnyView(TopAppsWidget(item: i)) }),
        WidgetKind(id: "claude", name: tr("Uso do Claude", "Claude usage"), view: { _, _ in AnyView(ClaudeWidget()) }),
        WidgetKind(id: "apps", name: tr("Apps fixos", "Pinned apps"),
                   actions: [WidgetAction(name: tr("Adicionar app…", "Add app…")) { AppsWidget.add($0, $1) }],
                   view: { i, s in AnyView(AppsWidget(item: i, store: s)) }),
        WidgetKind(id: "lixeira", name: tr("Lixeira", "Trash"),
                   actions: [WidgetAction(name: tr("Esvaziar Lixeira…", "Empty Trash…")) { _, _ in TrashWidget.empty() }],
                   view: { _, _ in AnyView(TrashWidget()) }),
        WidgetKind(id: "divisoria", name: tr("Divisória", "Divider"), hasTile: false, view: { _, _ in AnyView(SeparatorWidget()) })
    ]

    private static func metric(_ m: Metric, _ name: String) -> WidgetKind {
        WidgetKind(id: m.rawValue, name: name, options: [MetricWidget.look],
                   view: { i, _ in AnyView(MetricWidget(item: i, metric: m)) })
    }

    static func kind(_ id: String) -> WidgetKind? { all.first { $0.id == id } }
}

struct SeparatorWidget: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.25))
            .frame(width: 1, height: 22)
            .padding(.horizontal, 1)
    }
}
