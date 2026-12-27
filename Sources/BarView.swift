import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct BarView: View {
    @ObservedObject var store: BarStore
    @ObservedObject var metrics: BarMetrics
    @State private var dragging: UUID?

    var body: some View {
        SpreadRow(minWidth: metrics.width, size: metrics.row) {
            if store.items.isEmpty {
                Text(tr("Clique com o botão direito para adicionar um widget", "Right-click to add a widget"))
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: BarMetrics.tile)
            }
            ForEach(store.items) { item in
                if let kind = Catalog.kind(item.kind) {
                    TileView(item: item, kind: kind, store: store)
                        .opacity(dragging == item.id ? 0.5 : 1)
                        .contextMenu { itemMenu(item, kind) }
                        .onDrag {
                            dragging = item.id
                            clearDragWhenReleased()
                            return NSItemProvider(object: item.id.uuidString as NSString)
                        }
                        .onDrop(of: [UTType.text],
                                delegate: Reorder(target: item.id, store: store, dragging: $dragging))
                        .overlay(alignment: .trailing) {
                            // Fora do onDrag, para arrastar o canto não mover o widget.
                            if kind.canStretch(item) {
                                ResizeGrip(item: item, most: kind.stretch, store: store, metrics: metrics)
                            }
                        }
                }
            }
        }
        .fixedSize()
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { measure(geo.size.width) }
                .onChange(of: geo.size.width) { _, w in measure(w) }
        })
        .scaleEffect(metrics.scale)
        .frame(width: metrics.width, height: BarMetrics.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if Demo.on { Color(red: 0.07, green: 0.11, blue: 0.14) } else { Glass() } }
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
        .contentShape(Rectangle())
        .contextMenu { barMenu }
        .onDrop(of: [UTType.text], delegate: Reorder(target: nil, store: store, dragging: $dragging))
    }

    private func measure(_ width: CGFloat) {
        // Fora do ciclo de layout, para não redimensionar durante o desenho.
        DispatchQueue.main.async { if metrics.natural != width { metrics.natural = width } }
    }

    /// Soltar fora da barra não avisa ninguém; sem isto o item ficaria apagado.
    private func clearDragWhenReleased() {
        Task { @MainActor in
            repeat {
                try? await Task.sleep(for: .milliseconds(150))
            } while NSEvent.pressedMouseButtons & 1 == 1
            try? await Task.sleep(for: .milliseconds(150))
            dragging = nil
        }
    }

    @ViewBuilder
    private func itemMenu(_ item: BarItem, _ kind: WidgetKind) -> some View {
        ForEach(kind.options) { option in
            Picker(option.name, selection: Binding(
                get: { option.value(in: item) },
                set: { store.set(item.id, option: option.id, to: $0) }
            )) {
                ForEach(option.choices) { Text($0.name).tag($0.id) }
            }
        }
        ForEach(kind.actions) { action in
            Button(action.name) { action.run(item, store) }
        }
        if !kind.options.isEmpty || !kind.actions.isEmpty { Divider() }
        Button(tr("Mover para a esquerda", "Move left")) { store.nudge(item.id, by: -1) }
        Button(tr("Mover para a direita", "Move right")) { store.nudge(item.id, by: 1) }
        Button(tr("Remover ", "Remove ") + kind.name.lowercased()) { store.remove(item.id) }
        Divider()
        barMenu
    }

    @ViewBuilder
    private var barMenu: some View {
        Menu(tr("Adicionar", "Add")) {
            ForEach(Catalog.all) { kind in
                Button(kind.name) { store.add(kind.id) }
            }
        }
        Picker(tr("Quando uma janela encostar", "When a window touches it"), selection: $store.mode) {
            Text(tr("Esconder a barra", "Hide the strip")).tag(BarStore.Mode.hide)
            Text(tr("Ficar atrás das janelas", "Stay behind windows")).tag(BarStore.Mode.behind)
            Text(tr("Ficar por cima", "Stay on top")).tag(BarStore.Mode.above)
        }
        Toggle(tr("Mostrar em todas as telas", "Show on every display"), isOn: $store.allScreens)
        Toggle(tr("Abrir junto com o Mac", "Open at login"), isOn: Binding(
            get: { LoginItem.isOn },
            set: { LoginItem.set($0) }
        ))
        Divider()
        Button(tr("Sair do Baseline", "Quit Baseline")) { NSApplication.shared.terminate(nil) }
    }
}

struct TileView: View {
    let item: BarItem
    let kind: WidgetKind
    let store: BarStore

    var body: some View {
        if kind.hasTile {
            kind.view(item, store)
                .padding(.leading, 7)
                .padding(.trailing, kind.canStretch(item) ? 12 : 7)
                .frame(height: BarMetrics.tile)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        } else {
            kind.view(item, store).frame(height: BarMetrics.tile).contentShape(Rectangle())
        }
    }
}

struct Reorder: DropDelegate {
    let target: UUID?
    let store: BarStore
    @Binding var dragging: UUID?

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropEntered(info: DropInfo) {
        guard let id = dragging, let target else { return }
        MainActor.assumeIsolated {
            withAnimation(.easeInOut(duration: 0.18)) { store.move(id, over: target) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = tr("Não foi possível mudar a abertura automática", "Could not change the login setting")
            alert.informativeText = error.localizedDescription
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
