import BarricaKit
import SwiftUI

struct BottlesView: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false
    @State private var editing: Bottle?
    @State private var deleting: Bottle?
    @State private var installerTarget: Bottle?
    @State private var pickingInstaller = false

    var body: some View {
        Group {
            if model.bottles.isEmpty {
                ContentUnavailableView {
                    Label("Sin botellas", systemImage: "shippingbox")
                } description: {
                    Text(model.engines.isEmpty
                         ? "Instala primero un motor en «Motores»."
                         : "Una botella es un «disco C:» de Windows propio. Crea una para empezar.")
                } actions: {
                    Button("Nueva botella…") { creating = true }.disabled(model.engines.isEmpty)
                }
            } else {
                List(model.bottles) { bottle in
                    BottleRow(bottle: bottle)
                        .contextMenu { actions(for: bottle) }
                        .swipeActions { Button("Borrar", role: .destructive) { deleting = bottle } }
                }
                .barricaSoftScrollEdges()
            }
        }
        .navigationTitle("Botellas")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Label("Nueva botella", systemImage: "plus") }
                    .disabled(model.engines.isEmpty)
            }
        }
        .sheet(isPresented: $creating) { NewBottleSheet() }
        .sheet(item: $editing) { bottle in BottleSettingsSheet(bottle: bottle, original: bottle) }
        // SwiftUI pone isPresented a false antes de llamar al completion: la botella va aparte.
        .fileImporter(isPresented: $pickingInstaller, allowedContentTypes: [.windowsExecutable]) { result in
            if case .success(let url) = result, let bottle = installerTarget { model.runInstaller(url, in: bottle) }
            installerTarget = nil
        }
        .confirmationDialog(
            "¿Borrar «\(deleting?.name ?? "")»?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar botella y sus juegos", role: .destructive) {
                if let deleting { model.delete(deleting) }
            }
        } message: {
            Text("Se borra su disco C: completo, con partidas guardadas y juegos instalados dentro.")
        }
    }

    @ViewBuilder
    private func actions(for bottle: Bottle) -> some View {
        Button("Abrir unidad C:") { model.openDriveC(bottle) }
        Button("Ejecutar instalador (.exe)…") {
            installerTarget = bottle
            pickingInstaller = true
        }
        Button("Instalar Steam") { model.installSteam(in: bottle) }
        Button("Reparar Steam (ventana negra)") { model.fixSteam(in: bottle) }
        Divider()
        Button("Configuración de Wine (winecfg)") { model.runTool("winecfg", in: bottle) }
        Button("Editor del registro (regedit)") { model.runTool("regedit", in: bottle) }
        Button("Administrador de tareas") { model.runTool("taskmgr", in: bottle) }
        Divider()
        Button("Ajustes…") { editing = bottle }
        Button("Cerrar todos sus procesos") { model.kill(bottle) }
        Button("Borrar…", role: .destructive) { deleting = bottle }
    }
}

struct BottleRow: View {
    @Environment(AppModel.self) private var model
    let bottle: Bottle

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(bottle.name).font(.headline)
                Text("\(bottle.windowsVersion.displayName) · \(bottle.launch.graphics.displayName) · \(model.engine(for: bottle)?.manifest.name ?? bottle.engineID)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            let count = model.games.filter { $0.bottleID == bottle.id }.count
            Text(count == 1 ? "1 juego" : "\(count) juegos")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct NewBottleSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Juegos"
    @State private var engineID: String?
    @State private var windows: WindowsVersion = .win10
    @State private var retina = false

    var body: some View {
        Form {
            Section("Nueva botella") {
                TextField("Nombre", text: $name)
                Picker("Motor", selection: $engineID) {
                    ForEach(model.engines) { engine in
                        Text("\(engine.manifest.name) (\(engine.manifest.wineVersion))").tag(Optional(engine.id))
                    }
                }
                Picker("Windows", selection: $windows) {
                    ForEach(WindowsVersion.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Modo Retina (resolución nativa)", isOn: $retina)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onAppear { engineID = (model.engines.first { !$0.isExternal } ?? model.engines.first)?.id }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Crear") {
                    if let engine = model.engines.first(where: { $0.id == engineID }) {
                        model.createBottle(name: name, engine: engine, windows: windows, retina: retina)
                    }
                    dismiss()
                }
                .disabled(name.isEmpty || engineID == nil)
            }
        }
    }
}

struct BottleSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var bottle: Bottle
    let original: Bottle

    var body: some View {
        let isRunning = model.hasRunningGames(in: original)
        Form {
            if isRunning {
                Section {
                    Label(
                        "Hay un juego en marcha en esta botella. Ciérralo antes de cambiar la versión de Windows o la sincronización.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                    .font(.callout)
                }
            }
            Section("Botella") {
                TextField("Nombre", text: $bottle.name)
                Picker("Windows", selection: $bottle.windowsVersion) {
                    ForEach(WindowsVersion.allCases) { Text($0.displayName).tag($0) }
                }
                .disabled(isRunning)
                Toggle("Modo Retina", isOn: $bottle.retinaMode)
            }
            Section {
                Toggle("Ocultar disco del Mac (unidad Z:)", isOn: $bottle.isolateHostDrive)
            } header: {
                Text("Seguridad")
            } footer: {
                Text("Impide que los programas de esta botella accedan a tus archivos de macOS. Solo permite ejecutar programas instalados dentro de la unidad C: de la botella.")
                    .font(.caption)
            }
            Section("Por defecto para sus juegos") {
                Picker("Capa gráfica", selection: $bottle.launch.graphics) {
                    ForEach(GraphicsBackend.allCases.filter { $0 != .engineDefault }) { Text($0.displayName).tag($0) }
                }
                Picker("Sincronización", selection: $bottle.launch.sync) {
                    Text("msync (recomendada)").tag(SyncMode.msync)
                    Text("esync").tag(SyncMode.esync)
                    Text("Ninguna").tag(SyncMode.none)
                }
                .disabled(isRunning)
                Toggle("Anunciar AVX/AVX2", isOn: $bottle.launch.advertiseAVX)
                Toggle("HUD de Metal", isOn: $bottle.launch.metalHUD)
                Toggle("Metal 4 en D3DMetal (beta)", isOn: $bottle.launch.d3dmetalMetal4)
                TextField("WINEDEBUG", text: $bottle.launch.wineDebug)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar") {
                    model.save(bottle, previous: original)
                    dismiss()
                }
            }
        }
    }
}
