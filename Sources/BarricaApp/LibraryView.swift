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
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(model.games) { game in
                            GameCard(game: game, editing: $editing, showingLog: $showingLog)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .navigationTitle("Biblioteca")
        .toolbar {
            Button {
                importing = true
            } label: {
                Label("Añadir juego", systemImage: "plus")
            }
            .disabled(model.bottles.isEmpty)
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

struct GameCard: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @Binding var editing: Game?
    @Binding var showingLog: Game?

    var body: some View {
        let isRunning = model.running[game.id] != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Text(String(game.name.prefix(1)).uppercased())
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .frame(width: 52, height: 52)
                    .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                Spacer()
                if isRunning {
                    Label("En marcha", systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            Text(game.name).font(.headline).lineLimit(1)
            Text(model.bottle(for: game)?.name ?? "Botella desconocida")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(game.overrides.graphics?.displayName ?? "Gráficos de la botella")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                if isRunning {
                    Button(role: .destructive) { model.stop(game) } label: {
                        Label("Detener", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                } else {
                    Button { model.play(game) } label: {
                        Label("Jugar", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button { editing = game } label: { Image(systemName: "slider.horizontal.3") }
                    .help("Ajustes del juego")
            }
            .controlSize(.large)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .contextMenu {
            Button("Ajustes…") { editing = game }
            Button("Ver log") { showingLog = game }
            if let url = try? model.barrica.executableURL(for: game) {
                Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Divider()
            Button("Quitar de la biblioteca", role: .destructive) { model.remove(game) }
        }
    }
}

struct AddGameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let executable: URL
    @State private var name = ""
    @State private var bottleID: UUID?

    var body: some View {
        Form {
            Section("Nuevo juego") {
                TextField("Nombre", text: $name)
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
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .onAppear {
            name = executable.deletingPathExtension().lastPathComponent
            bottleID = (model.bottles.first {
                executable.path.hasPrefix(model.barrica.bottles.folder(for: $0).path + "/")
            } ?? model.bottles.first)?.id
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
        .frame(width: 560, height: 560)
        .onAppear {
            argumentsText = game.arguments.joined(separator: " ")
            originalArguments = argumentsText
            environmentText = game.overrides.environment.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar") {
                    // Partir por espacios rompería argumentos que los contienen: solo si se editaron.
                    if argumentsText != originalArguments {
                        game.arguments = argumentsText.split(separator: " ").map(String.init)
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
