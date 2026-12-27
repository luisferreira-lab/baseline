import Foundation

/// Um widget colocado na barra. As opções (estilo, cor...) são por unidade.
struct BarItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: String
    var options: [String: String] = [:]
}

/// Guarda a ordem e as opções. Salva sozinho a cada mudança.
@MainActor
final class BarStore: ObservableObject {
    private static let key = "itens"

    @Published var items: [BarItem] { didSet { save() } }
    /// O que a barra faz quando uma janela chega nela.
    enum Mode: String { case hide = "esconder", behind = "atras", above = "acima" }
    @Published var mode: Mode { didSet { defaults?.set(mode.rawValue, forKey: "modo") } }
    @Published var allScreens: Bool { didSet { defaults?.set(!allScreens, forKey: "soPrincipal") } }
    private let defaults: UserDefaults?

    static let full: [BarItem] = [
        BarItem(kind: "relogio"), BarItem(kind: "clima"), BarItem(kind: "dias"), BarItem(kind: "agenda"),
        BarItem(kind: "foco"), BarItem(kind: "sons"), BarItem(kind: "musica"), BarItem(kind: "divisoria"),
        BarItem(kind: "cpu"), BarItem(kind: "ram"), BarItem(kind: "gpu", options: ["visual": "anel"]),
        BarItem(kind: "temp"), BarItem(kind: "rede"), BarItem(kind: "proc"), BarItem(kind: "divisoria"),
        BarItem(kind: "claude"), BarItem(kind: "apps"), BarItem(kind: "lixeira")
    ]

    /// Sem defaults, a barra fica só na memória (usado no autoteste).
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        allScreens = !(defaults?.bool(forKey: "soPrincipal") ?? false)
        mode = defaults?.string(forKey: "modo").flatMap(Mode.init(rawValue:)) ?? .hide
        if let data = defaults?.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([BarItem].self, from: data) {
            if defaults!.integer(forKey: "versao") >= 2 {
                items = saved
            } else {
                // A versão 1 só tinha relógios: mantém o primeiro como estava e completa a barra.
                items = Self.full
                if let clock = saved.first(where: { $0.kind == "relogio" }) { items[0] = clock }
            }
        } else {
            items = Self.full
        }
        // Até a versão 3 só havia dois mostradores, escolhidos à mão; agora o padrão é um por dia.
        if let defaults, defaults.integer(forKey: "versao") < 4 {
            for i in items.indices where items[i].kind == "relogio" { items[i].options["estilo"] = "auto" }
        }
        defaults?.set(4, forKey: "versao")
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            defaults?.set(data, forKey: Self.key)
        }
        // O widget do relógio na mesa mostra o mesmo mostrador da barra.
        if defaults === UserDefaults.standard, let clock = items.first(where: { $0.kind == "relogio" }) {
            let choice = ClockChoice(style: ClockWidget.style.value(in: clock), skip: Int(clock.options["pular"] ?? "") ?? 0,
                                     tint: ClockWidget.tint.value(in: clock))
            if choice != Shared.read(ClockChoice.self, .clock) { Shared.write(choice, .clock) }
        }
    }

    func add(_ kind: String) { items.append(BarItem(kind: kind)) }

    func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    func set(_ id: UUID, option: String, to value: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].options[option] = value
    }

    func set(_ id: UUID, options: [String: String]) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].options.merge(options) { _, new in new }
    }

    /// Move uma posição para a esquerda (-1) ou direita (+1).
    func nudge(_ id: UUID, by step: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }),
              items.indices.contains(i + step) else { return }
        items.swapAt(i, i + step)
    }

    /// Leva o item arrastado para o lugar do item sobre o qual ele passou.
    func move(_ id: UUID, over target: UUID) {
        guard id != target,
              let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == target }) else { return }
        var copy = items
        let item = copy.remove(at: from)
        copy.insert(item, at: to)
        items = copy
    }
}
