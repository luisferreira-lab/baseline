import AppKit
import AVFoundation
import SwiftUI

// MARK: Sons ambiente

/// Gera o som na hora, sem arquivos: nunca há emenda audível nem licença envolvida.
final class NoiseMaker: @unchecked Sendable {
    var kind = "chuva"
    var volume: Float = 0.5
    private var seed: UInt32 = 2_463_534_242
    private var low: Float = 0, brown: Float = 0, pop: Float = 0, t: Float = 0, gain: Float = 0

    private func random() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max)
    }

    func fill(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let w = random() * 2 - 1
            t += 1 / 44_100
            if t > 3600 { t = 0 }
            brown = (brown + 0.02 * w) / 1.02
            var s: Float
            switch kind {
            case "mar":
                let wave = 0.5 + 0.5 * sin(t * 2 * .pi / 9)
                low += 0.12 * (w - low)
                s = brown * (0.8 + 2.2 * wave) + low * 0.35 * wave * wave
            case "fogo":
                if random() < 0.00022 { pop = 0.4 + random() * 0.6 }
                pop *= 0.985
                s = brown * 1.6 + pop * w * 0.7
            case "vento":
                let gust = 0.55 + 0.3 * sin(t * 0.47) + 0.15 * sin(t * 1.31)
                low += (0.01 + 0.05 * gust) * (w - low)
                s = low * 2.6 * gust
            default:
                low += 0.45 * (w - low)
                if random() < 0.0012 { pop = random() * 0.6 }
                pop *= 0.99
                s = low * 0.28 + pop * w * 0.4 + brown * 0.5
            }
            gain += (volume - gain) * 0.0005 // entrada suave, sem estalo
            out[i] = max(-1, min(1, s * gain))
        }
    }
}

@MainActor
final class SoundPlayer: ObservableObject {
    static let shared = SoundPlayer()
    @Published private(set) var playing = false
    private let maker = NoiseMaker()
    private let engine = AVAudioEngine()
    private var ready = false

    func set(_ kind: String, volume: String) {
        maker.kind = kind
        maker.volume = ["baixo": 0.25, "alto": 0.9][volume] ?? 0.5
    }

    func play(_ kind: String) {
        set(kind, volume: "medio")
        if !playing { toggle() }
    }

    func toggle() {
        if playing { engine.pause(); playing = false; return }
        if !ready {
            let maker = self.maker
            let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
            let node = AVAudioSourceNode(format: format) { _, _, frames, list in
                let buffers = UnsafeMutableAudioBufferListPointer(list)
                if let p = buffers.first?.mData?.assumingMemoryBound(to: Float.self) { maker.fill(p, Int(frames)) }
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            // Trocar de fone ou caixa de som para o motor; religa se estava tocando.
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let p = SoundPlayer.shared
                    if p.playing { p.playing = (try? p.engine.start()) != nil }
                }
            }
            ready = true
        }
        playing = (try? engine.start()) != nil
    }
}

struct SoundWidget: View {
    let item: BarItem
    let store: BarStore
    @ObservedObject private var player = SoundPlayer.shared

    static let sound = WidgetOption(id: "som", name: tr("Som", "Sound"), choices: [
        .init(id: "chuva", name: tr("Chuva", "Rain")), .init(id: "mar", name: tr("Mar", "Sea")),
        .init(id: "fogo", name: tr("Fogueira", "Campfire")), .init(id: "vento", name: tr("Vento", "Wind"))
    ])
    static let volume = WidgetOption(id: "volume", name: "Volume", choices: [
        .init(id: "medio", name: tr("Médio", "Medium")), .init(id: "baixo", name: tr("Baixo", "Low")), .init(id: "alto", name: tr("Alto", "High"))
    ])

    var body: some View {
        let id = Self.sound.value(in: item), level = Self.volume.value(in: item)
        let i = Self.sound.choices.firstIndex { $0.id == id } ?? 0
        let next = Self.sound.choices[(i + 1) % Self.sound.choices.count]
        HStack(spacing: 6) {
            Button { store.set(item.id, option: "som", to: next.id) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("Som", "Sound")).font(.system(size: 8, weight: .semibold)).foregroundStyle(Palette.quiet)
                    Text(Self.sound.choices[i].name).font(.system(size: 12, weight: .bold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(tr("Clique para trocar para ", "Click to switch to ") + next.name)
            RoundButton(symbol: player.playing ? "pause.fill" : "play.fill",
                        label: player.playing ? tr("Parar som", "Stop sound") : tr("Tocar som", "Play sound"), color: Palette.violet) {
                player.set(id, volume: level)
                player.toggle()
            }
        }
        .foregroundStyle(.white)
        .onChange(of: id + level) { player.set(id, volume: level) }
    }
}

// MARK: Tocando agora

struct Track: Equatable {
    var playing = false
    var title = ""
    var artist = ""
    var length = 0.0
    var position = 0.0
    var art: URL?

    /// Seis linhas: estado, título, artista, duração, posição e capa.
    init?(_ text: String, milliseconds: Bool) {
        let l = text.components(separatedBy: "\n")
        guard l.count >= 5, !l[1].isEmpty else { return nil }
        playing = l[0] == "playing"
        title = l[1]
        artist = l[2]
        length = (Double(l[3]) ?? 0) / (milliseconds ? 1000 : 1)
        position = Double(l[4]) ?? 0
        if l.count > 5, let u = URL(string: l[5]), u.scheme == "https" { art = u }
    }
}

@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()
    @Published private(set) var track: Track?
    @Published private(set) var app: String?      // "Spotify" ou "Music"
    @Published private(set) var refused = false
    private(set) var lastError = ""
    @Published private(set) var connected = UserDefaults.standard.bool(forKey: "musica.conectada")
    private var loop: Task<Void, Never>?

    private init() {
        if Demo.on {
            connected = true
            track = Demo.track
        } else if connected {
            start()
        }
    }

    private static func running() -> String? {
        for (id, name) in [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]
        where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { return name }
        return nil
    }

    func connect() {
        connected = true
        refused = false
        UserDefaults.standard.set(true, forKey: "musica.conectada")
        start()
    }

    private func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func refresh() async {
        // Conferir antes evita que o AppleScript abra o player sozinho.
        guard let name = Self.running() else { app = nil; track = nil; return }
        app = name
        let spotify = name == "Spotify"
        let source = """
        tell application "\(name)"
        if player state is stopped then return "stopped"
        set t to current track
        set r to (player state as text) & linefeed & (name of t) & linefeed & (artist of t)
        set d to duration of t
        set p to player position
        set r to r & linefeed & ((d div 1) as text) & linefeed & ((p div 1) as text)
        \(spotify ? "try\nset r to r & linefeed & (artwork url of t)\nend try" : "")
        return r
        end tell
        """
        let result = await Script.full(source)
        refused = result.denied
        lastError = result.error
        track = result.out.flatMap { Track($0, milliseconds: spotify) }
    }

    func send(_ command: String) {
        guard let app else { return }
        Task {
            _ = await Script.run("tell application \"\(app)\" to \(command)")
            await refresh()
        }
    }
}

struct MusicWidget: View {
    let item: BarItem
    @ObservedObject private var music = NowPlaying.shared

    var body: some View {
        if !music.connected {
            SetupTile(symbol: "music.note", title: tr("Tocando agora", "Now playing"), detail: tr("Conectar ao Spotify ou Música", "Connect to Spotify or Music")) { music.connect() }
        } else if music.refused {
            SetupTile(symbol: "music.note", title: tr("Sem permissão", "Not allowed"), detail: tr("Abrir Ajustes de Automação", "Open Automation settings")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        } else if let t = music.track {
            HStack(spacing: 5) {
                AsyncImage(url: t.art) { $0.resizable().scaledToFill() } placeholder: {
                    Image(systemName: "music.note").frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.12))
                }
                .frame(width: 27, height: 27).clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.title).font(.system(size: 10, weight: .bold))
                    Text(t.artist).font(.system(size: 9)).foregroundStyle(Palette.quiet)
                    Capsule().fill(.white.opacity(0.2)).frame(height: 2)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Palette.green)
                                .frame(width: (90 + item.extra) * min(1, t.length > 0 ? t.position / t.length : 0))
                        }
                }
                .lineLimit(1).frame(width: 90 + item.extra, alignment: .leading)
                control("backward.fill", tr("Faixa anterior", "Previous track"), "previous track")
                control(t.playing ? "pause.fill" : "play.fill", t.playing ? tr("Pausar", "Pause") : tr("Tocar", "Play"), "playpause")
                control("forward.fill", tr("Próxima faixa", "Next track"), "next track")
            }
            .foregroundStyle(.white)
        } else {
            Label(tr("Nada tocando", "Nothing playing"), systemImage: "music.note")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.quiet)
        }
    }

    private func control(_ symbol: String, _ label: String, _ command: String) -> some View {
        Button { music.send(command) } label: {
            Image(systemName: symbol).font(.system(size: 10)).frame(width: 15, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}
