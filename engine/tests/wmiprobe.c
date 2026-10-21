/* wmiprobe: consultas WMI de discos que hace Steam antes de conectar. Con el motor sin el parche 0003,
 * Win32_DiskPartition se queda colgada para siempre (GetLogicalDrives en bucle).
 * Compilar: x86_64-w64-mingw32-clang -O2 wmiprobe.c -o wmiprobe.exe -lole32 -loleaut32 -luuid -lwbemuuid
 * Probar:   barrica run <botella> wmiprobe.exe   (debe terminar en milisegundos) */
#define COBJMACROS
#include <windows.h>
#include <wbemidl.h>
#include <stdio.h>
int main(int argc, char **argv) {
    DWORD t = GetTickCount(); DWORD d = GetLogicalDrives();
    printf("GetLogicalDrives = 0x%lx (%lu ms)\n", d, GetTickCount() - t); fflush(stdout);
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoInitializeSecurity(NULL, -1, NULL, NULL, RPC_C_AUTHN_LEVEL_DEFAULT, RPC_C_IMP_LEVEL_IMPERSONATE, NULL, EOAC_NONE, NULL);
    IWbemLocator *loc; IWbemServices *svc; IEnumWbemClassObject *en;
    CoCreateInstance(&CLSID_WbemLocator, NULL, CLSCTX_INPROC_SERVER, &IID_IWbemLocator, (void **)&loc);
    BSTR ns = SysAllocString(L"ROOT\\CIMV2");
    IWbemLocator_ConnectServer(loc, ns, NULL, NULL, NULL, 0, NULL, NULL, &svc);
    const WCHAR *qs[] = { L"SELECT * FROM Win32_DiskPartition", L"SELECT * FROM Win32_DiskDrive", L"SELECT * FROM Win32_LogicalDisk" };
    for (int i = 0; i < 3; i++) {
        t = GetTickCount(); printf("%ls ... ", qs[i]); fflush(stdout);
        BSTR lang = SysAllocString(L"WQL"), q = SysAllocString(qs[i]);
        HRESULT hr = IWbemServices_ExecQuery(svc, lang, q, WBEM_FLAG_FORWARD_ONLY, NULL, &en);
        int n = 0; IWbemClassObject *obj; ULONG got;
        while (SUCCEEDED(hr) && IEnumWbemClassObject_Next(en, WBEM_INFINITE, 1, &obj, &got) == S_OK && got) { n++; IWbemClassObject_Release(obj); }
        printf("hr=0x%lx filas=%d (%lu ms)\n", hr, n, GetTickCount() - t); fflush(stdout);
    }
    return 0;
}
