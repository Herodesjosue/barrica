/* d3dprobe: crea un dispositivo D3D11 y otro D3D12 e imprime qué adaptador ve cada uno.
 * Sirve para comprobar que la capa gráfica elegida (D3DMetal, DXMT, DXVK, WineD3D) carga.
 * Compilar: x86_64-w64-mingw32-clang -O2 d3dprobe.c -o d3dprobe64.exe -ld3d11 -ldxgi -ldxguid
 */
#define COBJMACROS
#include <stdio.h>
#include <windows.h>
#include <d3d11.h>
#include <d3d12.h>
#include <dxgi.h>

static void print_adapter(const char *api, IDXGIAdapter *adapter)
{
    DXGI_ADAPTER_DESC desc;
    if (SUCCEEDED(IDXGIAdapter_GetDesc(adapter, &desc)))
        printf("%s adaptador: %ls (vendor 0x%04x, VRAM %llu MB)\n", api, desc.Description,
               desc.VendorId, (unsigned long long)desc.DedicatedVideoMemory >> 20);
}

int main(void)
{
    ID3D11Device *device = NULL;
    D3D_FEATURE_LEVEL level = 0;
    HRESULT hr;
    HMODULE d3d12;
    int ok = 1;

    printf("d3dprobe %d bits\n", (int)(sizeof(void *) * 8));

    hr = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, 0, NULL, 0, D3D11_SDK_VERSION,
                           &device, &level, NULL);
    printf("D3D11CreateDevice: hr=0x%08lx nivel=0x%x\n", hr, level);
    if (SUCCEEDED(hr))
    {
        IDXGIDevice *dxgi_device;
        IDXGIAdapter *adapter;
        if (SUCCEEDED(ID3D11Device_QueryInterface(device, &IID_IDXGIDevice, (void **)&dxgi_device)))
        {
            if (SUCCEEDED(IDXGIDevice_GetAdapter(dxgi_device, &adapter)))
            {
                print_adapter("D3D11", adapter);
                IDXGIAdapter_Release(adapter);
            }
            IDXGIDevice_Release(dxgi_device);
        }
        ID3D11Device_Release(device);
    }
    else ok = 0;

    if ((d3d12 = LoadLibraryA("d3d12.dll")))
    {
        PFN_D3D12_CREATE_DEVICE create = (PFN_D3D12_CREATE_DEVICE)GetProcAddress(d3d12, "D3D12CreateDevice");
        ID3D12Device *device12 = NULL;
        hr = create ? create(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&device12) : E_NOTIMPL;
        printf("D3D12CreateDevice: hr=0x%08lx\n", hr);
        if (SUCCEEDED(hr)) ID3D12Device_Release(device12);
    }
    else printf("d3d12.dll no disponible\n");

    fflush(stdout);
    /* Da tiempo a inspeccionar qué archivos tiene mapeados el proceso (lsof). */
    Sleep(GetEnvironmentVariableA("D3DPROBE_WAIT", NULL, 0) ? 5000 : 0);
    return ok ? 0 : 1;
}
