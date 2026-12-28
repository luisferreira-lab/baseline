import Combine
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: Apps fixos

@MainActor
final class RunningApps: ObservableObject {
    static let shared = RunningApps()
    struct App: Identifiable, Equatable { let id: String; let url: URL }

    @Published private(set) var ids: Set<String> = []
    /// Apps abertos com janela própria, na ordem em que foram abertos.
    @Published private(set) var open: [App] = []
    private var watch: NSKeyValueObservation?

    private init() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { RunningApps.shared.reload() }
            }
        }
        // Alguns apps só passam a ter ícone no Dock depois de abertos, e isso não gera aviso.
        watch = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { RunningApps.shared.reload() }
        }
        reload()
    }

    private func reload() {
        let all = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let now = Set(all.compactMap(\.bundleIdentifier))
        if now != ids { ids = now }
        guard !Demo.on else { return }
        let windowed = all.filter { $0.activationPolicy == .regular }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
            .compactMap { app in app.bundleIdentifier.flatMap { id in app.bundleURL.map { App(id: id, url: $0) } } }
        let list = Self.unique(windowed)
        if list != open { open = list }
    }

    /// Um app aberto duas vezes aparece uma vez só.
    static func unique(_ apps: [App]) -> [App] {
        var seen = Set<String>()
        return apps.filter { seen.insert($0.id).inserted }
    }

    /// Abertos que não estão fixos, divididos entre os que cabem e os que vão para o menu "+N".
    static func extras(_ open: [App], pinned: [String], limit: Int) -> (shown: [App], more: [App]) {
        let rest = open.filter { !pinned.contains($0.id) }
        // Com um só sobrando, o próprio ícone ocupa o mesmo lugar do "+1".
        if rest.count <= limit + 1 { return (rest, []) }
        return (Array(rest.prefix(limit)), Array(rest.dropFirst(limit)))
    }

    static func quit(_ id: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
    }
}

struct AppsWidget: View {
    let item: BarItem
    let store: BarStore
    @ObservedObject private var running = RunningApps.shared

    /// Como na foto de referência; outros entram por "Adicionar app…".
    static let standard = ["com.apple.finder", "com.spotify.client"]

    static let showOpen = WidgetOption(id: "abertos", name: tr("Apps abertos", "Open apps"), choices: [
        .init(id: "sim", name: tr("Mostrar", "Show")), .init(id: "nao", name: tr("Não mostrar", "Don't show"))
    ])
    static let limit = 9

    static func list(_ item: BarItem) -> [String] {
        item.options["apps"].map { $0.split(separator: "\n").map(String.init) } ?? standard
    }

    private var apps: [RunningApps.App] {
        Self.list(item).compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { .init(id: id, url: $0) }
        }
    }

    var body: some View {
        let pinned = apps
        let extra = Self.showOpen.value(in: item) == "sim"
            ? RunningApps.extras(running.open, pinned: Self.list(item), limit: Self.limit) : (shown: [], more: [])
        HStack(spacing: 5) {
            ForEach(pinned) { icon($0, pinned: true) }
            if !pinned.isEmpty, !extra.shown.isEmpty {
                Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 22)
            }
            ForEach(extra.shown) { icon($0, pinned: false) }
            if !extra.more.isEmpty { overflow(extra.more) }
            if pinned.isEmpty, extra.shown.isEmpty {
                SetupTile(symbol: "plus.app", title: tr("Apps fixos", "Pinned apps"), detail: tr("Adicionar app", "Add app")) { Self.add(item, store) }
            }
        }
    }

    private func name(_ app: RunningApps.App) -> String {
        let shown = FileManager.default.displayName(atPath: app.url.path)
        return shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }

    private func show(_ app: RunningApps.App) {
        AppPreview.shared.close()
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
    }

    private func icon(_ app: RunningApps.App, pinned: Bool) -> some View {
        let name = name(app), on = running.ids.contains(app.id)
        return Button { show(app) } label: {
            VStack(spacing: 0) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 27, height: 27)
                Circle().fill(on ? .white : .clear).frame(width: 3, height: 3)
            }
        }
        .buttonStyle(.plain).accessibilityLabel(name)
        .background(HoverArea { inside, rect in
            if inside { AppPreview.shared.enter(.init(id: app.id, url: app.url, name: name), at: rect) }
        })
        .contextMenu {
            if pinned {
                Button(tr("Remover \(name) da barra", "Remove \(name) from the strip")) {
                    store.set(item.id, option: "apps", to: Self.list(item).filter { $0 != app.id }.joined(separator: "\n"))
                }
            } else {
                Button(tr("Manter \(name) na barra", "Keep \(name) in the strip")) {
                    store.set(item.id, option: "apps", to: (Self.list(item) + [app.id]).joined(separator: "\n"))
                }
            }
            // O Finder fica sempre aberto; encerrá-lo só o reiniciaria.
            if on, app.id != "com.apple.finder" {
                Button(tr("Encerrar \(name)", "Quit \(name)")) { RunningApps.quit(app.id) }
            }
            Divider()
            Button(tr("Adicionar app…", "Add app…")) { Self.add(item, store) }
            if Self.showOpen.value(in: item) == "sim" {
                Button(tr("Não mostrar apps abertos", "Don't show open apps")) { store.set(item.id, option: "abertos", to: "nao") }
            } else {
                Button(tr("Mostrar apps abertos", "Show open apps")) { store.set(item.id, option: "abertos", to: "sim") }
            }
        }
    }

    private func overflow(_ apps: [RunningApps.App]) -> some View {
        Menu {
            ForEach(apps) { app in Button(name(app)) { show(app) } }
        } label: {
            Text("+\(apps.count)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(tr("Outros apps abertos", "Other open apps"))
    }

    static func add(_ item: BarItem, _ store: BarStore) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Adicionar", "Add")
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        var all = list(item)
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !all.contains(id) { all.append(id) }
        store.set(item.id, option: "apps", to: all.joined(separator: "\n"))
    }
}

// MARK: Lixeira

struct TrashWidget: View {
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        } label: {
            Image(systemName: hovering ? "trash.fill" : "trash")
                .font(.system(size: 16)).foregroundStyle(.white)
                .frame(width: 20, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(tr("Lixeira", "Trash")).accessibilityLabel(tr("Lixeira", "Trash"))
        .onDrop(of: [.fileURL], isTargeted: $hovering) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    NSWorkspace.shared.recycle([url]) { _, error in
                        guard let error else { return }
                        DispatchQueue.main.async { Ask.warn(tr("Não foi possível mover para a Lixeira", "Could not move to the Trash"), error.localizedDescription) }
                    }
                }
            }
            return true
        }
    }

    static func empty() {
        guard Ask.confirm(tr("Esvaziar a Lixeira?", "Empty the Trash?"), info: tr("Os itens serão apagados e não poderão ser recuperados.", "The items will be deleted and cannot be recovered."),
                          action: tr("Esvaziar", "Empty")) else { return }
        Task { @MainActor in
            if await Script.run("tell application \"Finder\" to if (count of items of trash) > 0 then empty trash") == nil {
                Ask.warn(tr("A Lixeira não foi esvaziada", "The Trash was not emptied"), tr("Permita que o Baseline controle o Finder em Ajustes, Privacidade e Segurança, Automação.", "Allow Baseline to control Finder in Settings, Privacy & Security, Automation."))
            }
        }
    }
}

// MARK: Uso do Claude

struct ClaudeUsage: Codable, Equatable {
    struct Window: Codable, Equatable { let used_percentage: Double?; let resets_at: Double? }
    struct Limits: Codable, Equatable { let five_hour: Window?; let seven_day: Window? }
    let saved: Double
    let rate_limits: Limits

    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Baseline/claude.json")

    static func load() -> ClaudeUsage? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(ClaudeUsage.self, from: $0) }
    }

    /// Porcentagem ainda válida; um limite que já renovou volta a zero.
    static func percent(_ w: Window?, now: Double) -> Double? {
        guard let w, let used = w.used_percentage else { return nil }
        if let r = w.resets_at, r <= now { return 0 }
        return used
    }
}

struct ClaudeWidget: View {
    let item: BarItem
    @State private var usage = Demo.on ? Demo.usage : ClaudeUsage.load()
    private let timer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    static func renews(_ at: Double?, now: Double) -> String {
        guard let at, at > now else { return tr("renovado", "renewed") }
        let h = Int((at - now) / 3600)
        if h >= 24 { return "\(h / 24) d" }
        return h >= 1 ? "\(h) h" : "\(max(1, Int((at - now) / 60))) min"
    }

    var body: some View {
        Group {
            if let usage {
                let now = Date().timeIntervalSince1970
                let old = now - usage.saved > 3600
                HStack(spacing: 5) {
                    gauge(tr("Sessão", "Session"), "5 h", usage.rate_limits.five_hour, now)
                    gauge(tr("Semana", "Week"), "7 d", usage.rate_limits.seven_day, now)
                }
                .opacity(old ? 0.55 : 1)
                .help(tr("Lido ", "Read ") + Date(timeIntervalSince1970: usage.saved).formatted(date: .abbreviated, time: .shortened))
            } else {
                SetupTile(symbol: "gauge.with.dots.needle.33percent", title: tr("Uso do Claude", "Claude usage"), detail: tr("Como conectar", "How to connect")) {
                    let script = "~/Applications/Baseline.app/Contents/Resources/claude-usage.sh"
                    Ask.warn(tr("Conectar ao Claude Code", "Connect to Claude Code"),
                             tr("No Claude Code, peça: “configure minha statusline para usar o script \(script)”. Os números aparecem depois da primeira resposta.",
                                "In Claude Code, ask: “set my status line to \(script)”. The numbers appear after the first response."))
                }
            }
        }
        .foregroundStyle(.white)
        .onReceive(timer) { _ in if !Demo.on { usage = ClaudeUsage.load() } }
    }

    private func gauge(_ name: String, _ short: String, _ w: ClaudeUsage.Window?, _ now: Double) -> some View {
        let p = ClaudeUsage.percent(w, now: now)
        return HStack(spacing: 5) {
            Ring(fraction: (p ?? 0) / 100, color: Palette.coral) {
                VStack(spacing: -1) {
                    Text(p.map { "\(Int($0.rounded()))%" } ?? "–").font(.system(size: 9, weight: .bold))
                    Text(short).font(.system(size: 7, weight: .semibold)).foregroundStyle(Palette.quiet)
                }
            }
            if item.extra >= 90 {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.system(size: 10, weight: .semibold))
                    Text(Self.renews(w?.resets_at, now: now)).font(.system(size: 9)).foregroundStyle(Palette.quiet)
                }
                .lineLimit(1).frame(width: item.extra / 2 - 5, alignment: .leading)
            }
        }
        .help(name + tr(": renova em ", ": renews in ") + Self.renews(w?.resets_at, now: now))
        .accessibilityElement(children: .combine)
    }
}
