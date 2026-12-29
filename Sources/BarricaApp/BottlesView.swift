import AppKit
import BarricaKit
import SwiftUI
import UniformTypeIdentifiers

struct BottlesView: View {
    @Environment(AppModel.self) private var model
    @State private var creating = false
    @State private var editing: Bottle?
    @State private var recipesBottle: Bottle?
    @State private var scanningBottle: Bottle?
    @State private var deleting: Bottle?
    @State private var installerTarget: Bottle?
    @State private var pickingInstaller = false
    @State private var importingBackup = false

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
                    BottleRow(bottle: bottle, onRecipes: { recipesBottle = bottle }, onSettings: { editing = bottle })
                        .contextMenu { actions(for: bottle) }
                        .swipeActions { Button("Borrar", role: .destructive) { deleting = bottle } }
                }
                .barricaSoftScrollEdges()
            }
        }
        .navigationTitle("Botellas")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { importingBackup = true } label: { Label("Importar respaldo", systemImage: "square.and.arrow.down") }
                    .help("Importar un respaldo .tar.gz de una botella")
                Button { creating = true } label: { Label("Nueva botella", systemImage: "plus") }
                    .disabled(model.engines.isEmpty)
            }
        }
        .sheet(isPresented: $creating) { NewBottleSheet() }
        .sheet(item: $editing) { bottle in BottleSettingsSheet(bottle: bottle, original: bottle) }
        .sheet(item: $recipesBottle) { bottle in BottleRecipesSheet(bottleID: bottle.id) }
        .sheet(item: $scanningBottle) { bottle in BottleScanSheet(bottle: bottle) }
        // SwiftUI pone isPresented a false antes de llamar al completion: la botella va aparte.
        .fileImporter(isPresented: $pickingInstaller, allowedContentTypes: [.windowsExecutable]) { result in
            if case .success(let url) = result, let bottle = installerTarget { model.runInstaller(url, in: bottle) }
            installerTarget = nil
        }
        .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.gzip, UTType(filenameExtension: "gz") ?? .data]) { result in
            if case .success(let url) = result { model.importBottle(from: url) }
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
        Button("Buscar juegos instalados…") { scanningBottle = bottle }
        Button("Dependencias y recetas…") { recipesBottle = bottle }
        Button("Abrir unidad C:") { model.openDriveC(bottle) }
        Button("Ejecutar instalador (.exe)…") {
            installerTarget = bottle
            pickingInstaller = true
        }
        Button("Instalar Steam") { model.installSteam(in: bottle) }
        Button("Reparar Steam (ventana negra)") { model.fixSteam(in: bottle) }
        Divider()
        Button("Clonar botella") { model.cloneBottle(bottle) }
        Button("Exportar respaldo…") { exportBottleWithPanel(bottle) }
        Divider()
        Button("Configuración de Wine (winecfg)") { model.runTool("winecfg", in: bottle) }
        Button("Editor del registro (regedit)") { model.runTool("regedit", in: bottle) }
        Button("Administrador de tareas") { model.runTool("taskmgr", in: bottle) }
        Divider()
        Button("Ajustes…") { editing = bottle }
        Button("Cerrar todos sus procesos") { model.kill(bottle) }
        Button("Borrar…", role: .destructive) { deleting = bottle }
    }

    private func exportBottleWithPanel(_ bottle: Bottle) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(PathSafety.sanitizeFileName(bottle.name)).barrica-bottle.tar.gz"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            model.exportBottle(bottle, to: url)
        }
    }
}

struct BottleRow: View {
    @Environment(AppModel.self) private var model
    let bottle: Bottle
    let onRecipes: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(bottle.name).font(.headline)
                    if bottle.isolateHostDrive {
                        Label("Aislada", systemImage: "lock.shield.fill")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .barricaGlassBadge(tint: .blue)
                    }
                    if bottle.blockNetwork {
                        Label("Sin red", systemImage: "wifi.slash")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .barricaGlassBadge(tint: .orange)
                    }
                }
                Text("\(bottle.windowsVersion.displayName) · \(bottle.launch.graphics.displayName) · \(model.engine(for: bottle)?.manifest.name ?? bottle.engineID)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            let count = model.games.filter { $0.bottleID == bottle.id }.count
            Text(count == 1 ? "1 juego" : "\(count) juegos")
                .font(.caption)
                .foregroundStyle(.secondary)
            BarricaActionGroup(spacing: 6) {
                Button {
                    onRecipes()
                } label: {
                    Label("Dependencias", systemImage: "puzzlepiece.extension")
                }
                .barricaSecondaryActionStyle()
                .controlSize(.small)

                Button {
                    onSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .barricaSecondaryActionStyle()
                .controlSize(.small)
                .help("Ajustes de la botella")
            }
        }
        .padding(.vertical, 6)
    }
}

struct BottleRecipesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bottleID: UUID

    private var bottle: Bottle? {
        model.bottles.first { $0.id == bottleID }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let bottle {
                Form {
                    ForEach(RecipeCategory.allCases) { category in
                        let items = RecipeCatalog.all.filter { $0.category == category }
                        if !items.isEmpty {
                            Section(category.displayName) {
                                ForEach(items) { recipe in
                                    let installed = bottle.installedRecipes.contains(recipe.id)
                                    HStack(alignment: .center, spacing: 12) {
                                        Image(systemName: recipe.symbol)
                                            .font(.title3)
                                            .foregroundStyle(.tint)
                                            .frame(width: 28)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 8) {
                                                Text(recipe.name).font(.headline)
                                                if installed {
                                                    Label("Instalado", systemImage: "checkmark.circle.fill")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(.green)
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 2)
                                                        .barricaGlassBadge(tint: .green)
                                                }
                                            }
                                            Text(recipe.summary)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer()
                                        Button(installed ? "Reinstalar" : "Instalar") {
                                            model.installRecipe(recipe, in: bottle)
                                        }
                                        .barricaSecondaryActionStyle()
                                        .disabled(model.activity != nil)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .frame(width: 580, height: 540)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Cerrar") { dismiss() }
            }
        }
    }
}

struct BottleScanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bottle: Bottle
    @State private var items: [DiscoveredExecutable] = []
    @State private var addedIDs: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("No se encontraron juegos nuevos", systemImage: "magnifyingglass")
                } description: {
                    Text("Escaneé Program Files, Games y Steam dentro de «\(bottle.name)» y no encontré ejecutables nuevos que añadir.")
                }
            } else {
                List(items) { item in
                    HStack(spacing: 12) {
                        GameIconView(image: AppModel.extractIcon(from: item.executableURL), name: item.name, size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(item.name).font(.headline)
                                if let profile = item.matchedProfile {
                                    CompatBadge(profile: profile)
                                }
                            }
                            Text(item.windowsPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if addedIDs.contains(item.id) {
                            Label("Añadido", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        } else {
                            Button("Añadir") {
                                model.addDiscoveredGame(item, in: bottle)
                                addedIDs.insert(item.id)
                            }
                            .barricaSecondaryActionStyle()
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(width: 600, height: 460)
        .onAppear {
            items = model.scanGames(in: bottle)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Cerrar") { dismiss() }
            }
        }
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
                Toggle("Aislar archivos del Mac (sandbox + ocultar Z: y carpetas personales)", isOn: $bottle.isolateHostDrive)
                Toggle("Bloquear acceso a internet (sin red IP)", isOn: $bottle.blockNetwork)
            } header: {
                Text("Seguridad y aislamiento")
            } footer: {
                Text("Aplica un sandbox del sistema operativo que impide acceder a tus carpetas personales de macOS (Escritorio, Documentos, Descargas, llaves SSH) y, si lo activas, bloquea toda conexión de red. Con el aislamiento de archivos activo solo podrás lanzar programas dentro de la unidad C: de la botella.")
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
                Toggle("Game Mode de macOS", isOn: $bottle.launch.gameMode)
                Toggle("Anunciar AVX/AVX2", isOn: $bottle.launch.advertiseAVX)
                Toggle("HUD de Metal", isOn: $bottle.launch.metalHUD)
                Toggle("Metal 4 en D3DMetal (beta)", isOn: $bottle.launch.d3dmetalMetal4)
                TextField("WINEDEBUG", text: $bottle.launch.wineDebug)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 650)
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
