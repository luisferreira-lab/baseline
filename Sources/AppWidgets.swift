import Combine
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: Apps fixos

@MainActor
final class RunningApps: ObservableObject {
    static let shared = RunningApps()
    @Published private(set) var ids: Set<String> = []

    private init() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { RunningApps.shared.reload() }
            }
        }
        reload()
    }

    private func reload() {
        ids = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
    }
}

struct AppsWidget: View {
    let item: BarItem
    let store: BarStore
    @ObservedObject private var running = RunningApps.shared

    /// Como na foto de referência; outros entram por "Adicionar app…".
    static let standard = ["com.apple.finder", "com.spotify.client"]

    static func list(_ item: BarItem) -> [String] {
        item.options["apps"].map { $0.split(separator: "\n").map(String.init) } ?? standard
    }

    private var apps: [(id: String, url: URL)] {
        Self.list(item).compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { (id, $0) }
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(apps, id: \.id) { app in
                let name = FileManager.default.displayName(atPath: app.url.path)
                Button {
                    AppPreview.shared.close()
                    NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                } label: {
                    VStack(spacing: 0) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 27, height: 27)
                        Circle().fill(running.ids.contains(app.id) ? .white : .clear).frame(width: 3, height: 3)
                    }
                }
                .buttonStyle(.plain).accessibilityLabel(name)
                .background(HoverArea { inside, rect in
                    if inside { AppPreview.shared.enter(.init(id: app.id, url: app.url, name: name), at: rect) }
                })
                .contextMenu {
                    Button(tr("Remover \(name) da barra", "Remove \(name) from the strip")) {
                        store.set(item.id, option: "apps",
                                  to: Self.list(item).filter { $0 != app.id }.joined(separator: "\n"))
                    }
                    Button(tr("Adicionar app…", "Add app…")) { Self.add(item, store) }
                }
            }
            if apps.isEmpty {
                SetupTile(symbol: "plus.app", title: tr("Apps fixos", "Pinned apps"), detail: tr("Adicionar app", "Add app")) { Self.add(item, store) }
            }
        }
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
