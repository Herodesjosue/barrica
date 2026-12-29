import AppKit
import BarricaKit
import SwiftUI

@main
struct BarricaApp: App {
    @State private var model = AppModel()

    init() {
        // Al lanzarse con `swift run` no hay bundle: sin esto la ventana no pasa al frente.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        WindowGroup("Barrica") {
            ContentView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 540)
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(after: .newItem) {
                Button("Recargar") { model.reload() }
                    .keyboardShortcut("r")
                Button("Buscar actualizaciones…") { model.checkForUpdates(silent: false) }
            }
        }
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case library, bottles, engines, d3dmetal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: "Biblioteca"
        case .bottles: "Botellas"
        case .engines: "Motores"
        case .d3dmetal: "D3DMetal"
        }
    }

    var symbol: String {
        switch self {
        case .library: "gamecontroller"
        case .bottles: "shippingbox"
        case .engines: "gearshape.2"
        case .d3dmetal: "cpu"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var section: SidebarSection? = .library

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $section) { item in
                Label(item.title, systemImage: item.symbol).tag(item)
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                if let update = model.availableUpdate {
                    Button {
                        NSWorkspace.shared.open(update.downloadURL ?? update.releaseURL)
                    } label: {
                        Label("Actualizar a v\(update.version)", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .barricaProminentActionStyle()
                    .controlSize(.small)
                    .padding(10)
                }
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 205, max: 240)
        } detail: {
            switch section ?? .library {
            case .library: LibraryView()
            case .bottles: BottlesView()
            case .engines: EnginesView()
            case .d3dmetal: D3DMetalView()
            }
        }
        .overlay(alignment: .bottom) {
            if let activity = model.activity {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(activity)
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .barricaGlassCapsule()
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .padding(.bottom, 18)
            }
        }
        .alert("Algo falló", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
