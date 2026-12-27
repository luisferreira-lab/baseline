import AppKit
import Combine
import SwiftUI

/// Medidas da faixa. A largura muda com o monitor.
@MainActor
final class BarMetrics: ObservableObject {
    /// Medidas da tela principal, para o diagnóstico.
    static weak var main: BarMetrics?
    static let height: CGFloat = 42
    static let tile: CGFloat = 34
    @Published var width: CGFloat = 1200
    /// Largura que o conteúdo pede; se passar da tela, tudo encolhe junto.
    @Published var natural: CGFloat = 1200
    var hidden = false
    var resizing = false
    let row = RowSize()
    /// Quanto ainda dá para alargar um widget. Pode encolher tudo em até 15% antes de parar.
    var room: CGFloat { width / 0.85 - row.content }

    var scale: CGFloat { min(1, width / max(natural, 1)) }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// Faixa fina de ponta a ponta, colada na borda de baixo de uma tela. Não rouba o foco.
@MainActor
final class BarPanel: NSPanel {
    let metrics = BarMetrics()
    private let displayID: CGDirectDisplayID
    private let store: BarStore
    private var watch: AnyCancellable?
    private var timer: Timer?
    private var tick = 0
    private var covered = false
    private var menuOpen = false
    private var lastHover = Date.distantPast

    init(store: BarStore, displayID: CGDirectDisplayID) {
        self.store = store
        self.displayID = displayID
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: BarMetrics.height),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        appearance = NSAppearance(named: .darkAqua)

        let host = ClickThroughHost(rootView: AnyView(BarView(store: store, metrics: metrics)))
        host.sizingOptions = []
        contentView = host

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(place),
                       name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
        watch = store.$mode.sink { [weak self] mode in
            // @Published avisa antes de gravar; por isso o valor vem por parâmetro.
            self?.apply(mode)
        }
        place()
    }

    private var target: NSScreen? { NSScreen.screens.first { $0.displayID == displayID } }

    /// A tela foi desligada ou excluída nas opções.
    func shutDown() {
        watch = nil
        timer?.invalidate()
        timer = nil
        orderOut(nil)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @objc private func menuBegan() { menuOpen = true }
    @objc private func menuEnded() { menuOpen = false }

    private func apply(_ mode: BarStore.Mode) {
        level = mode == .behind ? NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) : .floating
        timer?.invalidate()
        timer = nil
        covered = false
        slide(hidden: false)
        guard mode == .hide else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchWindows() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func home(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: BarMetrics.height)
    }

    @objc private func place() {
        guard let screen = target else { return }
        let width = screen.frame.width - 16
        if metrics.width != width { metrics.width = width }
        var frame = home(on: screen)
        if metrics.hidden { frame.origin.y -= BarMetrics.height }
        setFrame(frame, display: true)
    }

    /// Some quando uma janela chega na faixa; volta quando o mouse encosta na borda de baixo.
    private func watchWindows() {
        guard let screen = target else { return }
        let bar = home(on: screen)
        tick += 1
        if tick % 4 == 0 { covered = Self.isCovered(bar, screenHeight: NSScreen.screens[0].frame.height) }

        let mouse = NSEvent.mouseLocation
        let inside = mouse.x >= bar.minX && mouse.x <= bar.maxX && mouse.y >= bar.minY - 1
        let reach = metrics.hidden ? bar.minY + 1.5 : bar.maxY + 4
        let busy = menuOpen || AppPreview.shared.isOpen || (metrics.resizing && NSEvent.pressedMouseButtons != 0)
        if busy || (inside && mouse.y <= reach) { lastHover = Date() }
        slide(hidden: covered && Date().timeIntervalSince(lastHover) > 0.5)
    }

    /// Olha só posição e tamanho das janelas comuns; isso não exige permissão.
    static func isCovered(_ bar: NSRect, screenHeight: CGFloat) -> Bool {
        // O sistema mede as janelas a partir do topo da tela principal.
        let strip = CGRect(x: bar.minX, y: screenHeight - bar.maxY, width: bar.width, height: bar.height)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return list.contains { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let box = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: box as CFDictionary) else { return false }
            let overlap = rect.intersection(strip)
            return !overlap.isNull && overlap.height > 4 && overlap.width > 4
        }
    }

    private func slide(hidden: Bool) {
        guard hidden != metrics.hidden, let screen = target else { return }
        metrics.hidden = hidden
        var frame = home(on: screen)
        if hidden { frame.origin.y -= BarMetrics.height }
        ignoresMouseEvents = hidden
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().setFrame(frame, display: true)
            animator().alphaValue = hidden ? 0 : 1
        }
    }

    func savePhoto(to path: String) {
        guard let view = contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// Aceita o primeiro clique mesmo com outro app em foco.
final class ClickThroughHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fundo translúcido do sistema.
struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
