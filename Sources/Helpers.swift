import AppKit
import SwiftUI

/// AppleScript em um processo à parte, para nunca travar a barra.
enum Script {
    struct Result: Sendable {
        let out: String?
        let error: String
        /// -1743: o macOS negou o controle do outro app.
        var denied: Bool { out == nil && error.contains("-1743") }
    }

    static func run(_ source: String) async -> String? { await full(source).out }

    static func full(_ source: String) async -> Result {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(), out = Pipe(), err = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", source]
                p.standardOutput = out
                p.standardError = err
                do { try p.run() } catch {
                    done.resume(returning: Result(out: nil, error: "\(error)"))
                    return
                }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                let problem = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
                done.resume(returning: Result(out: p.terminationStatus == 0 ? text : nil, error: problem))
            }
        }
    }
}

@MainActor
enum Ask {
    static func text(_ title: String, info: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Salvar", "Save"))
        alert.addButton(withTitle: tr("Cancelar", "Cancel"))
        alert.window.initialFirstResponder = field
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let v = field.stringValue.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    static func confirm(_ title: String, info: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: tr("Cancelar", "Cancel"))
        NSApplication.shared.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func warn(_ title: String, _ info: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

struct RoundButton: View {
    let symbol: String
    let label: String
    let color: Color
    var size: CGFloat = 22
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.black.opacity(0.8))
                .frame(width: size, height: size)
                .background(color, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Convite mostrado quando um widget ainda depende de uma ação sua.
struct SetupTile: View {
    let symbol: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Palette.blue)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 10, weight: .semibold))
                    Text(detail).font(.system(size: 9)).foregroundStyle(Palette.quiet)
                }
            }
            .foregroundStyle(.white).lineLimit(1).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
