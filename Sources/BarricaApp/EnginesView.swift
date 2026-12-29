import BarricaKit
import SwiftUI
import UniformTypeIdentifiers

struct EnginesView: View {
    @Environment(AppModel.self) private var model
    private enum ImportMode { case install, register }
    @State private var importMode: ImportMode?

    var body: some View {
        Group {
            if model.engines.isEmpty {
                ContentUnavailableView {
                    Label("Sin motores", systemImage: "gearshape.2")
                } description: {
                    Text("Compila el motor con engine/build-engine.sh e instala el .tar.xz resultante, o registra un Wine que ya tengas (por ejemplo, el de Whisky).")
                } actions: {
                    Button("Instalar motor…") { importMode = .install }
                    Button("Registrar Wine existente…") { importMode = .register }
                }
            } else {
                List(model.engines) { engine in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(engine.manifest.name).font(.headline)
                            if engine.isExternal {
                                Text("externo").font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        Text("\(engine.manifest.wineVersion) · \(engine.manifest.arch)\(engine.manifest.wow64 ? " · 32 y 64 bits" : "")")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if !engine.manifest.features.isEmpty {
                            Text(engine.manifest.features.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(engine.root.path).font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                    .contextMenu {
                        Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([engine.root]) }
                        Button(engine.isExternal ? "Quitar referencia" : "Desinstalar", role: .destructive) {
                            model.removeEngine(engine)
                        }
                    }
                }
                .barricaSoftScrollEdges()
            }
        }
        .navigationTitle("Motores")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { importMode = .register } label: { Label("Registrar Wine existente", systemImage: "link") }
                Button { importMode = .install } label: { Label("Instalar motor", systemImage: "plus") }
            }
        }
        // Un único fileImporter: con dos en la misma vista SwiftUI solo presenta uno.
        .fileImporter(
            isPresented: Binding(get: { importMode != nil }, set: { if !$0 { importMode = nil } }),
            allowedContentTypes: importMode == .register ? [.folder] : [UTType(filenameExtension: "xz") ?? .data, .folder]
        ) { [importMode] result in
            guard case .success(let url) = result else { return }
            if importMode == .register { model.registerEngine(at: url) } else { model.installEngine(from: url) }
        }
    }
}

struct D3DMetalView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var askingLicense = false

    var body: some View {
        Form {
            Section("Estado") {
                if let current = model.gptkInstalls.first {
                    LabeledContent("D3DMetal", value: current.version)
                    LabeledContent("Ubicación", value: current.root.path)
                } else {
                    Text("No hay D3DMetal importado. Sin él, los juegos DirectX 12 no funcionan; los DirectX 11 usan DXMT.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Licencia de Apple") {
                Text(GPTKStore.licenseSummary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Descargar el Game Porting Toolkit (Apple ID gratuito)", destination: GPTKStore.downloadPage)
                if model.gptkLicenseAccepted {
                    Label("Licencia aceptada", systemImage: "checkmark.seal").foregroundStyle(.green)
                } else {
                    Button("Acepto la licencia de Apple") { model.acceptGPTKLicense() }
                }
            }
            Section {
                Button("Importar desde el .dmg o una carpeta…") {
                    if model.gptkLicenseAccepted { importing = true } else { askingLicense = true }
                }
            } footer: {
                Text("Usa el «Evaluation environment for Windows games» (GPTK 3.0 o 4.0). Barrica copia su carpeta redist/lib sin modificarla.")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .barricaSoftScrollEdges()
        .navigationTitle("D3DMetal")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.diskImage, .folder]) { result in
            if case .success(let url) = result { model.importGPTK(from: url) }
        }
        .alert("Licencia de Apple", isPresented: $askingLicense) {
            Button("Acepto e importo") {
                model.acceptGPTKLicense()
                importing = true
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(GPTKStore.licenseSummary)
        }
    }
}
