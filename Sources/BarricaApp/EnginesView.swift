import BarricaKit
import SwiftUI
import UniformTypeIdentifiers

struct EnginesView: View {
    @Environment(AppModel.self) private var model
    private enum ImportMode { case install, register }
    @State private var importMode: ImportMode?
    @State private var showingRemote = false

    var body: some View {
        Group {
            if model.engines.isEmpty {
                ContentUnavailableView {
                    Label("Sin motores", systemImage: "gearshape.2")
                } description: {
                    Text("Descarga un motor precompilado desde GitHub, instala un .tar.xz local o registra un Wine que ya tengas.")
                } actions: {
                    Button("Descargar desde GitHub…") { showingRemote = true }
                        .barricaProminentActionStyle()
                    Button("Instalar archivo…") { importMode = .install }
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
                Button { showingRemote = true } label: { Label("Descargar desde GitHub", systemImage: "icloud.and.arrow.down") }
                    .help("Buscar y descargar motores precompilados desde GitHub Releases")
                Button { importMode = .register } label: { Label("Registrar Wine existente", systemImage: "link") }
                Button { importMode = .install } label: { Label("Instalar motor", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $showingRemote) {
            RemoteEnginesSheet()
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
            Section("Apple Silicon y Rendimiento") {
                LabeledContent("Chip", value: model.hardware.chipName)
                if model.hardware.performanceCores > 0 {
                    LabeledContent(
                        "Núcleos CPU",
                        value: "\(model.hardware.performanceCores) rendimiento · \(model.hardware.efficiencyCores) eficiencia"
                    )
                }
                LabeledContent(
                    "Memoria unificada",
                    value: "\(model.hardware.memoryGB) GB (presupuesto seguro ~\(model.hardware.recommendedGameBudgetGB) GB)"
                )
                LabeledContent("Ray Tracing por hardware") {
                    Label(
                        model.hardware.supportsHardwareRayTracing ? "Compatible (Metal)" : "No disponible en este chip",
                        systemImage: model.hardware.supportsHardwareRayTracing ? "checkmark.seal.fill" : "xmark.circle"
                    )
                    .foregroundStyle(model.hardware.supportsHardwareRayTracing ? .green : .secondary)
                }
                if model.hardware.isLowMemoryProfile {
                    Text("En equipos de 16 GB o menos, cierra apps pesadas antes de jugar y mantén Modo Retina apagado para evitar uso de swap.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Caché de shaders") {
                LabeledContent("Espacio ocupado", value: model.shaderCache.formattedSize)
                Button("Limpiar caché de shaders (Metal / DXMT / DXVK)") {
                    model.clearShaderCache()
                }
                .disabled(model.activity != nil || model.shaderCache.totalBytes == 0)
            }
            Section("Estado de D3DMetal") {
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

struct RemoteEnginesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if model.loadingRemoteEngines {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Consultando GitHub Releases…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.remoteEngines.isEmpty {
                ContentUnavailableView {
                    Label("Sin motores publicados todavía", systemImage: "icloud.slash")
                } description: {
                    Text("Cuando ejecutes el workflow «Build & Release Engine» en GitHub Actions, los motores precompilados aparecerán aquí listos para descargar con verificación SHA-256.")
                } actions: {
                    Button("Volver a comprobar") { model.loadRemoteEngines() }
                }
            } else {
                List(model.remoteEngines) { release in
                    let installed = model.engines.contains { $0.id == release.id }
                    HStack(spacing: 12) {
                        Image(systemName: "gearshape.2.fill")
                            .font(.title2)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(release.id).font(.headline)
                                if release.sha256URL != nil {
                                    Label("SHA-256", systemImage: "checkmark.shield.fill")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .barricaGlassBadge(tint: .green)
                                }
                            }
                            Text("\(release.formattedSize) · \(release.tag)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if installed {
                            Label("Instalado", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        } else {
                            Button("Descargar") {
                                model.downloadEngine(release)
                                dismiss()
                            }
                            .barricaProminentActionStyle()
                            .disabled(model.activity != nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(width: 560, height: 420)
        .onAppear { model.loadRemoteEngines() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Recargar") { model.loadRemoteEngines() }
                    .disabled(model.loadingRemoteEngines)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Cerrar") { dismiss() }
            }
        }
    }
}
