import BarricaKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let windowsExecutable = UTType(filenameExtension: "exe") ?? .data
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var pendingExecutable: URL?
    @State private var editing: Game?
    @State private var showingLog: Game?

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 16)]

    var body: some View {
        Group {
            if model.games.isEmpty {
                ContentUnavailableView {
                    Label("Tu biblioteca está vacía", systemImage: "gamecontroller")
                } description: {
                    Text(model.bottles.isEmpty
                         ? "Crea primero una botella en «Botellas»; luego añade aquí el .exe de un juego."
                         : "Añade el .exe de un juego, o instala Steam desde «Botellas».")
                } actions: {
                    Button("Añadir juego…") { importing = true }
                        .disabled(model.bottles.isEmpty)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(model.games) { game in
                            GameCard(game: game, editing: $editing, showingLog: $showingLog)
                        }
                    }
                    .padding(24)
                }
                .barricaSoftScrollEdges()
            }
        }
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.updateCompatDB()
                } label: {
                    Label("Actualizar compatibilidad", systemImage: "arrow.triangle.2.circlepath")
                }
                .help("Actualizar base de compatibilidad desde GitHub")

                Button {
                    importing = true
                } label: {
                    Label("Añadir juego", systemImage: "plus")
                }
                .disabled(model.bottles.isEmpty)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.windowsExecutable]) { result in
            if case .success(let url) = result { pendingExecutable = url }
        }
        .sheet(item: $pendingExecutable) { url in
            AddGameSheet(executable: url)
        }
        .sheet(item: $editing) { game in
            GameSettingsSheet(game: game)
        }
        .sheet(item: $showingLog) { game in
            LogSheet(game: game)
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct GameIconView: View {
    let image: NSImage?
    let name: String
    var size: CGFloat = 56

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        } else {
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                .frame(width: size, height: size)
                .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(.tint.opacity(0.22), lineWidth: 1)
                )
        }
    }
}

struct GameCard: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @Binding var editing: Game?
    @Binding var showingLog: Game?
    @State private var isHovering = false

    var body: some View {
        let isRunning = model.isRunning(game)
        let profile = model.compatProfile(for: game)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                GameIconView(image: model.icon(for: game), name: game.name, size: 56)
                Spacer()
                if isRunning {
                    Label("En marcha", systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .barricaGlassBadge(tint: .green)
                } else if let profile {
                    CompatBadge(profile: profile)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(game.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(model.bottle(for: game)?.name ?? "Botella desconocida")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(graphicsSummary(profile: profile))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            BarricaActionGroup(spacing: 8) {
                if isRunning {
                    Button(role: .destructive) { model.stop(game) } label: {
                        Label("Detener", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .barricaDestructiveActionStyle()
                } else {
                    Button { model.play(game) } label: {
                        Label("Jugar", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .barricaProminentActionStyle()
                }
                Button { editing = game } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .barricaSecondaryActionStyle()
                .help("Ajustes del juego")
            }
            .controlSize(.large)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.primary.opacity(isHovering ? 0.16 : 0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isHovering ? 0.10 : 0.04), radius: isHovering ? 12 : 6, y: isHovering ? 4 : 2)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) { isHovering = hovering }
        }
        .contextMenu {
            if isRunning {
                Button("Detener", role: .destructive) { model.stop(game) }
                Button("Forzar cierre", role: .destructive) { model.stop(game, force: true) }
                Divider()
            }
            Button("Ajustes…") { editing = game }
            Button("Ver log") { showingLog = game }
            if let url = try? model.barrica.executableURL(for: game) {
                Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Divider()
            Button("Quitar de la biblioteca", role: .destructive) { model.remove(game) }
        }
    }

    private func graphicsSummary(profile: CompatProfile?) -> String {
        if let explicit = game.overrides.graphics {
            return explicit.displayName
        }
        if let profile {
            var parts: [String] = []
            if let gfx = profile.graphics { parts.append("Auto · \(gfx.displayName)") }
            else { parts.append("Perfil automático") }
            if profile.advertiseAVX == true { parts.append("AVX") }
            return parts.joined(separator: " · ")
        }
        return "Gráficos de la botella"
    }
}

struct CompatBadge: View {
    let profile: CompatProfile

    private var color: Color {
        switch profile.rating {
        case .verified: .green
        case .playable: .blue
        case .unsupported: .orange
        }
    }

    private var symbol: String {
        switch profile.rating {
        case .verified: "checkmark.seal.fill"
        case .playable: "sparkles"
        case .unsupported: "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        Label(profile.rating.displayName, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .barricaGlassBadge(tint: color)
            .help(profile.notes.isEmpty ? "Perfil automático: \(profile.name)" : profile.notes.joined(separator: "\n"))
    }
}

struct AddGameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let executable: URL
    @State private var name = ""
    @State private var bottleID: UUID?
    @State private var previewIcon: NSImage?
    @State private var matchedProfile: CompatProfile?

    var body: some View {
        Form {
            Section("Nuevo juego") {
                HStack(spacing: 14) {
                    GameIconView(image: previewIcon, name: name.isEmpty ? "J" : name, size: 48)
                    TextField("Nombre", text: $name)
                }
                LabeledContent("Ejecutable", value: executable.path)
                    .lineLimit(2)
                Picker("Botella", selection: $bottleID) {
                    ForEach(model.bottles) { bottle in
                        Text(bottle.name).tag(Optional(bottle.id))
                    }
                }
                if let machine = PEFile.machine(of: executable) {
                    LabeledContent("Arquitectura", value: machine.is64Bit ? "64 bits" : "32 bits")
                }
            }
            if let profile = matchedProfile {
                Section("Perfil automático detectado") {
                    LabeledContent("Compatibilidad") {
                        CompatBadge(profile: profile)
                    }
                    if let graphics = profile.graphics {
                        LabeledContent("Capa recomendada", value: graphics.displayName)
                    }
                    if profile.advertiseAVX == true {
                        LabeledContent("AVX / AVX2", value: "Activado automáticamente")
                    }
                    ForEach(profile.notes, id: \.self) { note in
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(profile.rating == .unsupported ? .orange : .secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .onAppear {
            matchedProfile = model.compatProfile(for: executable)
            name = matchedProfile?.name ?? executable.deletingPathExtension().lastPathComponent
            bottleID = (model.bottles.first {
                executable.path.hasPrefix(model.barrica.bottles.folder(for: $0).path + "/")
            } ?? model.bottles.first)?.id
            previewIcon = AppModel.extractIcon(from: executable)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Añadir") {
                    if let bottle = model.bottles.first(where: { $0.id == bottleID }) {
                        model.addGame(name: name, executable: executable, bottle: bottle)
                    }
                    dismiss()
                }
                .disabled(name.isEmpty || bottleID == nil)
            }
        }
    }
}

/// Selector de tres estados: heredar de la botella, sí o no.
struct InheritedToggle: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        Picker(title, selection: $value) {
            Text("Como la botella").tag(Bool?.none)
            Text("Sí").tag(Bool?.some(true))
            Text("No").tag(Bool?.some(false))
        }
    }
}

struct GameSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var game: Game
    @State private var argumentsText = ""
    @State private var originalArguments = ""
    @State private var environmentText = ""

    var body: some View {
        Form {
            Section("Juego") {
                TextField("Nombre", text: $game.name)
                TextField("Ejecutable", text: $game.executable)
                TextField("Argumentos", text: $argumentsText, prompt: Text("-dx11 -skipintro"))
            }
            Section("Ejecución") {
                Picker("Capa gráfica", selection: $game.overrides.graphics) {
                    Text("Como la botella").tag(GraphicsBackend?.none)
                    ForEach(GraphicsBackend.allCases.filter { $0 != .engineDefault }) { backend in
                        Text(backend.displayName).tag(Optional(backend))
                    }
                }
                InheritedToggle(title: "Ray Tracing (DXR)", value: $game.overrides.rayTracing)
                InheritedToggle(title: "Escalado MetalFX", value: $game.overrides.metalFX)
                Picker("Límite de FPS", selection: $game.overrides.maxFrameRate) {
                    Text("Como la botella").tag(Int?.none)
                    Text("Sin límite").tag(Int?.some(0))
                    Text("30 FPS").tag(Int?.some(30))
                    Text("60 FPS").tag(Int?.some(60))
                    Text("90 FPS").tag(Int?.some(90))
                    Text("120 FPS").tag(Int?.some(120))
                }
                Picker("Escalado espacial DXMT", selection: $game.overrides.dxmtSpatialUpscale) {
                    Text("Como la botella").tag(Double?.none)
                    Text("Apagado").tag(Double?.some(1.0))
                    Text("1.25×").tag(Double?.some(1.25))
                    Text("1.5×").tag(Double?.some(1.5))
                    Text("2.0×").tag(Double?.some(2.0))
                }
                InheritedToggle(title: "Anunciar AVX/AVX2", value: $game.overrides.advertiseAVX)
                InheritedToggle(title: "HUD de Metal", value: $game.overrides.metalHUD)
                InheritedToggle(title: "Metal 4 en D3DMetal (beta)", value: $game.overrides.d3dmetalMetal4)
            }
            Section {
                TextEditor(text: $environmentText)
                    .font(.body.monospaced())
                    .frame(minHeight: 70)
            } header: {
                Text("Variables de entorno")
            } footer: {
                Text("Una por línea: CLAVE=VALOR").font(.caption)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 670)
        .onAppear {
            argumentsText = CommandLineArguments.join(game.arguments)
            originalArguments = argumentsText
            environmentText = game.overrides.environment.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar") {
                    if argumentsText != originalArguments {
                        game.arguments = CommandLineArguments.split(argumentsText)
                    }
                    game.overrides.environment = Self.parse(environmentText)
                    model.save(game)
                    dismiss()
                }
            }
        }
    }

    static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = String(line[line.index(after: equals)...]) }
        }
        return result
    }
}

struct LogSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                Text(model.latestLog(for: game))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .defaultScrollAnchor(.bottom)
            Divider()
            HStack {
                Spacer()
                Button("Cerrar") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .frame(width: 760, height: 480)
    }
}
