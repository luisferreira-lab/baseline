import AppKit
import SwiftUI

@main
enum BaselineApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--check") {
            check()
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
    private var panel: BarPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = BarPanel(store: BarStore())
        self.panel = panel
        panel.orderFrontRegardless()

        // --report <arquivo.png>: salva uma imagem da barra e um .json com as leituras.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--report"), i + 1 < args.count {
            let path = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
                panel.savePhoto(to: path)
                Task { @MainActor in
                    _ = await SelfTest.run(reportTo: path.replacingOccurrences(of: ".png", with: ".json"))
                }
            }
        }
    }
}
