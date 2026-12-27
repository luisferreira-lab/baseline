import AppKit
import ScreenCaptureKit
import SwiftUI

/// Miniaturas das janelas de um app, mostradas acima do ícone fixo.
/// As imagens ficam só na memória e somem quando o painel fecha.
@MainActor
final class AppPreview: ObservableObject {
    static let shared = AppPreview()

    struct Subject: Equatable { let id: String; let url: URL; let name: String }
    struct Shot: Identifiable { let id: CGWindowID; let title: String; let image: NSImage }
    enum Phase { case loading, ready, empty, closed, locked }

    @Published private(set) var subject: Subject?
    @Published private(set) var shots: [Shot] = []
    @Published private(set) var phase = Phase.loading

    private var panel: NSPanel?
    private var anchor = NSRect.zero
    private var pending: Task<Void, Never>?
    private var timer: Timer?
    private var leftAt: Date?

    var isOpen: Bool { subject != nil }

    /// Espera um instante, para não abrir quando o mouse só está de passagem.
    func enter(_ s: Subject, at rect: NSRect) {
        pending?.cancel()
        if subject == s { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(self?.isOpen == true ? 90 : 350))
            guard !Task.isCancelled, rect.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation),
                  NSEvent.pressedMouseButtons == 0 else { return }
            self?.open(s, at: rect)
        }
    }

    func close() {
        pending?.cancel()
        timer?.invalidate()
        timer = nil
        subject = nil
        shots = []
        panel?.orderOut(nil)
    }

    private func open(_ s: Subject, at rect: NSRect) {
        subject = s
        anchor = rect
        shots = []
        leftAt = nil
        if NSRunningApplication.runningApplications(withBundleIdentifier: s.id).isEmpty {
            phase = .closed
        } else if !CGPreflightScreenCaptureAccess() {
            phase = .locked
        } else {
            phase = .loading
            Task { await load(s) }
        }
        show()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchMouse() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func load(_ s: Subject) async {
        let found = await Self.capture(s.id, limit: 4)
        guard subject == s else { return }
        shots = found
        phase = found.isEmpty ? .empty : .ready
        show()
    }

    static func capture(_ bundleID: String, limit: Int) async -> [Shot] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return [] }
        let windows = content.windows
            .filter {
                $0.owningApplication?.bundleIdentifier == bundleID && $0.windowLayer == 0
                    && $0.frame.width > 120 && $0.frame.height > 90 && ($0.isOnScreen || !($0.title ?? "").isEmpty)
            }
            .sorted { ($0.isOnScreen ? 1 : 0, $0.frame.width) > ($1.isOnScreen ? 1 : 0, $1.frame.width) }
            .prefix(limit)
        var shots: [Shot] = []
        for w in windows {
            let fit = min(PreviewView.thumb.width / w.frame.width, PreviewView.thumb.height / w.frame.height)
            let size = CGSize(width: w.frame.width * fit, height: w.frame.height * fit)
            let config = SCStreamConfiguration()
            config.width = Int(size.width * 2)
            config.height = Int(size.height * 2)
            config.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: w)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { continue }
            shots.append(Shot(id: w.windowID, title: w.title ?? "", image: NSImage(cgImage: image, size: size)))
        }
        return shots
    }

    /// Fecha quando o mouse sai do ícone, do painel e do caminho entre os dois.
    private func watchMouse() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let path = NSRect(x: anchor.minX - 12, y: anchor.minY - 6, width: anchor.width + 24,
                          height: panel.frame.maxY - anchor.minY + 6)
        if path.contains(mouse) || panel.frame.insetBy(dx: -6, dy: -6).contains(mouse) {
            leftAt = nil
            return
        }
        let left = leftAt ?? Date()
        leftAt = left
        if Date().timeIntervalSince(left) > 0.25 { close() }
    }

    private func show() {
        if panel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .statusBar
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.appearance = NSAppearance(named: .darkAqua)
            p.contentView = ClickThroughHost(rootView: AnyView(PreviewView(model: self)))
            panel = p
        }
        // O SwiftUI atualiza o conteúdo na próxima volta; só então o tamanho é o certo.
        DispatchQueue.main.async { [weak self] in self?.fit() }
    }

    private func fit() {
        guard isOpen, let panel, let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) } ?? NSScreen.screens[0]
        let x = min(max(screen.frame.minX + 8, anchor.midX - size.width / 2), screen.frame.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x.rounded(), y: anchor.maxY + 12, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    /// Traz a janela escolhida. Sem a permissão de Acessibilidade, o macOS só deixa trazer o app inteiro.
    func raise(_ shot: Shot) {
        guard let s = subject else { return }
        let several = shots.count > 1
        close()
        if several, !AXIsProcessTrusted(), !UserDefaults.standard.bool(forKey: "pediuAcessibilidade") {
            UserDefaults.standard.set(true, forKey: "pediuAcessibilidade")
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        if AXIsProcessTrusted(), let pid = NSRunningApplication.runningApplications(withBundleIdentifier: s.id).first?.processIdentifier {
            var list: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list)
            for window in list as? [AXUIElement] ?? [] {
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
                guard title as? String == shot.title else { continue }
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                break
            }
        }
        NSWorkspace.shared.openApplication(at: s.url, configuration: .init())
    }

    func openApp() {
        guard let s = subject else { return }
        close()
        NSWorkspace.shared.openApplication(at: s.url, configuration: .init())
    }

    func allow() {
        close()
        CGRequestScreenCaptureAccess()
    }

    /// Conteúdo inventado para `--demo miniaturas`.
    func demo() {
        func fake(_ hue: CGFloat) -> NSImage {
            NSImage(size: PreviewView.thumb, flipped: false) { r in
                NSColor(calibratedHue: hue, saturation: 0.25, brightness: 0.95, alpha: 1).setFill(); r.fill()
                NSColor(calibratedHue: hue, saturation: 0.5, brightness: 0.5, alpha: 1).setFill()
                NSRect(x: 0, y: r.height - 16, width: r.width, height: 16).fill()
                for i in 0..<5 { NSRect(x: 14, y: r.height - 36 - CGFloat(i) * 15, width: r.width * (i % 2 == 0 ? 0.8 : 0.6), height: 6).fill() }
                return true
            }
        }
        subject = Subject(id: "com.apple.Notes", url: URL(fileURLWithPath: "/System/Applications/Notes.app"), name: tr("Notas", "Notes"))
        shots = [Shot(id: 1, title: tr("Ideias", "Ideas"), image: fake(0.12)), Shot(id: 2, title: tr("Lista de compras", "Shopping list"), image: fake(0.55))]
        phase = .ready
        anchor = NSRect(x: 700, y: 4, width: 27, height: 34)
        show()
    }

    func savePhoto(to path: String) {
        guard let view = panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

struct PreviewView: View {
    static let thumb = CGSize(width: 208, height: 130)
    @ObservedObject var model: AppPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let s = model.subject {
                HStack(spacing: 6) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: s.url.path)).resizable().frame(width: 18, height: 18)
                    Text(s.name).font(.system(size: 12, weight: .semibold))
                }
            }
            switch model.phase {
            case .loading: note(tr("Carregando…", "Loading…"))
            case .empty: button(tr("Nenhuma janela aberta. Clique para abrir.", "No open windows. Click to open."), model.openApp)
            case .closed: button(tr("Fechado. Clique para abrir.", "Not running. Click to open."), model.openApp)
            case .locked:
                note(tr("As miniaturas precisam da permissão de Gravação de Tela.\nDepois de permitir, o Baseline precisa reabrir.",
                        "Previews need the Screen Recording permission.\nBaseline has to reopen after you allow it."))
                button(tr("Permitir miniaturas", "Allow previews"), model.allow)
            case .ready:
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(model.shots) { shot in
                        Button { model.raise(shot) } label: {
                            VStack(spacing: 5) {
                                Image(nsImage: shot.image).resizable().scaledToFit()
                                    .frame(maxWidth: Self.thumb.width, maxHeight: Self.thumb.height)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.2)))
                                Text(shot.title.isEmpty ? " " : shot.title).font(.system(size: 11)).lineLimit(1)
                                    .frame(maxWidth: max(90, shot.image.size.width))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(11)
        .fixedSize()
        .background(Color(red: 0.09, green: 0.13, blue: 0.16), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.18)))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Palette.quiet)
    }

    private func button(_ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.blue).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
