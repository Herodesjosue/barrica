import Foundation

/// Capa que traduce Direct3D a algo que el Mac entiende.
public enum GraphicsBackend: String, Codable, Sendable, CaseIterable, Identifiable {
    /// D3DMetal en juegos de 64 bits si está importado; si no, DXMT.
    case auto
    /// D3DMetal de Apple (D3D11/D3D12, solo 64 bits). Se importa del Game Porting Toolkit.
    case d3dmetal
    /// DXMT (D3D10/D3D11 sobre Metal, 32 y 64 bits).
    case dxmt
    /// DXVK-macOS 1.10.3 (D3D10/D3D11 sobre Vulkan/MoltenVK).
    case dxvk
    /// La implementación de Wine sobre OpenGL 4.1. La única madura para D3D9 y anteriores.
    case wined3d
    /// Lo que el motor haga por su cuenta (motores externos que no aceptan selección).
    case engineDefault = "engine-default"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "Automático"
        case .d3dmetal: "D3DMetal (DX11/DX12)"
        case .dxmt: "DXMT (DX10/DX11)"
        case .dxvk: "DXVK (DX10/DX11)"
        case .wined3d: "WineD3D (DX9 y anteriores)"
        case .engineDefault: "Lo que decida el motor"
        }
    }
}
