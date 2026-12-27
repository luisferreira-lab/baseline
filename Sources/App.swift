import AppKit
import Combine
import SwiftUI

@main
enum BaselineApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--check") {
            check()
            RunLoop.main.run()
        }
        // --focus toggle|reset: faz o mesmo pedido que o widget e os Atalhos fazem, e sai.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--focus"), i + 1 < args.count {
            Task { @MainActor in
                if args[i + 1] == "reset" { _ = try? await ResetFocusIntent().perform() } else { _ = try? await ToggleFocusIntent().perform() }
                try? await Task.sleep(for: .seconds(1))
                exit(0)
            }
            RunLoop.main.run()
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // sem ícone no Dock
        withExtendedLifetime(delegate) { app.run() }
    }

    /// `make check`: confere a lógica e os sensores no terminal, sem abrir a barra.
    @MainActor private static func check() {
        _ = SystemMonitor.shared
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6)) // três leituras dos sensores
            exit(await SelfTest.run(reportTo: nil) ? 0 : 1)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = BarStore(defaults: Demo.on ? nil : .standard)
    /// Para as ações dos Atalhos alcançarem a barra em uso.
    static weak var current: BarStore?
    private var panels: [CGDirectDisplayID: BarPanel] = [:]
    private var watch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Demo.on {
            store.items = Demo.items
            store.mode = .above
            store.allScreens = false
        }
        NotificationCenter.default.addObserver(self, selector: #selector(syncScreens),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        syncScreens()
        if !Demo.on {
            Self.current = store
            FocusTimer.shared.adopt()
            Shared.onFocusRequest { FocusTimer.shared.adopt() }
        }
        // @Published avisa antes de gravar; a volta pelo main lê o valor já novo.
        watch = store.$allScreens.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.syncScreens() }
        }

        // --report <arquivo.png>: salva uma imagem da barra e um .json com as leituras.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--report"), i + 1 < args.count {
            let path = args[i + 1]
            Task { @MainActor in await report(to: path) }
        }
    }

    /// Uma barra por tela, acompanhando monitores ligados e desligados.
    @objc private func syncScreens() {
        let screens = store.allScreens ? NSScreen.screens : Array(NSScreen.screens.prefix(1))
        let ids = screens.compactMap(\.displayID)
        for (id, panel) in panels where !ids.contains(id) {
            panel.shutDown()
            panels[id] = nil
        }
        for id in ids where panels[id] == nil {
            let panel = BarPanel(store: store, displayID: id)
            panels[id] = panel
            panel.orderFrontRegardless()
        }
        BarMetrics.main = ids.first.flatMap { panels[$0]?.metrics }
    }

    private func report(to path: String) async {
        try? await Task.sleep(for: .seconds(Demo.on ? 2 : 9))
        guard let panel = NSScreen.screens.first?.displayID.flatMap({ panels[$0] }) else { return }
        panel.savePhoto(to: path)
        if Demo.variant == "miniaturas" {
            AppPreview.shared.demo()
            try? await Task.sleep(for: .seconds(1))
            AppPreview.shared.savePhoto(to: path)
        }
        if Demo.variant == "widgets" { Demo.saveWidgets(to: path) }
        if Demo.variant == "arrasto" { await Demo.dragGrip(panel, store) }
        if Demo.on { exit(0) }
        let hidden = panel.metrics.hidden
        try? await Task.sleep(for: .seconds(6))
        _ = await SelfTest.run(reportTo: path.replacingOccurrences(of: ".png", with: ".json"),
                               extra: ["hiddenAtPhoto": hidden, "hiddenLater": panel.metrics.hidden, "strips": panels.count,
                                       "focusRunning": FocusTimer.shared.end != nil])
    }
}
