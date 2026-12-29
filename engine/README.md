# Motor de Barrica

`build-engine.sh` genera `barrica-wine-<versión>.tar.xz`: Wine x86_64 con WoW64 (programas de
32 y 64 bits) compilado del árbol FOSS de CrossOver, listo para `barrica engine install`.

```bash
engine/build-engine.sh                 # todos los pasos
engine/build-engine.sh wine bundle     # solo algunos
CLEAN=1 engine/build-engine.sh wine    # reconfigurar Wine desde cero
CLEAN=1 WITH_GSTREAMER=1 engine/build-engine.sh wine bundle   # compilar con soporte multimedia GStreamer
```

### Soporte opcional de GStreamer (Media Foundation y cinemáticas)

Para habilitar `winegstreamer.so` (necesario para reproducir vídeos y cinemáticas de juegos como *Resident Evil 2/3* sin saltarlos):

1. Instala el paquete **runtime** y el paquete **development** universales oficiales desde
   `https://gstreamer.freedesktop.org/download/#macos` (quedan en `/Library/Frameworks/GStreamer.framework`).
2. Compila el motor pasando `WITH_GSTREAMER=1` (junto con `CLEAN=1` si ya existía un `build-wine` anterior sin GStreamer).

Pasos:

| Paso | Qué hace |
|---|---|
| `fetch` | Descarga lo de `versions.env` y verifica cada SHA-256 |
| `tools` | bison 3.8 y pkgconf (arm64); descomprime llvm-mingw para las DLL de Windows |
| `deps` | gmp, nettle, gnutls, freetype y SDL2 en x86_64; copia MoltenVK |
| `wine` | Aplica `patches/`, configura con `--enable-archs=i386,x86_64` y compila |
| `bundle` | Copia las dylibs con rutas `@rpath`, añade wine-mono, wine-gecko, DXMT, DXVK, licencias y `barrica-engine.json` |
| `package` | Crea el `.tar.xz` y su `.sha256` en `out/` |

Todo queda en `~/Library/Developer/Barrica/engine-build` (`BARRICA_BUILD_DIR` lo cambia). Cada
paso deja su log en `logs/`.

## Detalles que importan

- **Xcode 27 solo trae compiladores arm64.** El motor se compila para x86_64 con
  `/usr/bin/clang -arch x86_64` desde un shell `arch -x86_64`. Así `uname` dice x86_64 y los
  programas de prueba de `configure` corren con Rosetta.
- **llvm-mingw trae su propio `clang`**, así que va al final del `PATH`. Wine encuentra los compiladores
  de mingw por su prefijo.
- **No se pasa `--with-opengl`:** en macOS `winemac.drv` usa CGL, y el check de EGL (que es para X11/Wayland)
  haría fallar `configure`.
- **Dependencias relocalizables.** Las dylibs van en `lib/` con id `@rpath/…`, y las librerías de Wine
  tienen `LC_RPATH @loader_path/../../`. `bundle` falla si alguna sigue enlazada contra la carpeta de
  compilación.
- **DXMT:** `winemetal.{dll,so}` va dentro del árbol de Wine, porque enlaza con `@loader_path/winemac.so`.
  `d3d11`, `dxgi` y `d3d10core` van en `lib/barrica/dxmt` y el lanzador los antepone.

## Parches

- `0001-ntdll-add-WINEDLLPATH_PREPEND.patch`: carpetas que se buscan *antes* que las DLL integradas
  de Wine. Así se elige D3DMetal, DXMT o DXVK por proceso sin tocar el prefijo. CrossOver hace lo
  mismo con `prepend_dll_path()`, pero la llama desde `cxcompatdb.so`, que es cerrado.

- `0002-kernelbase-add-BARRICA_EXTRA_ARGS.patch`: añade argumentos a los procesos hijos cuyo ejecutable
  coincide, p. ej. `BARRICA_EXTRA_ARGS="steamwebhelper.exe=--in-process-gpu"`. Es lo que hace visible la
  interfaz de Steam: sin él, Chromium compone en otro proceso y la ventana sale negra.

- `0003-ntdll-NtQueryDirectoryObject-read-BOOLEAN-bytes.patch`: llvm-mingw pasa los `BOOLEAN` que van por
  la pila escribiendo solo su byte bajo, y el `ntdll.so` compilado con el clang de Apple comparaba 32 bits.
  Con basura en la pila, `restart` salía verdadero y `GetLogicalDrives` entraba en un bucle infinito. WMI
  `Win32_DiskPartition` se colgaba, y Steam, que la consulta antes de conectar, se quedaba en el login sin
  conectar nunca. Se revisaron los demás syscalls con `BOOLEAN` en registros (`NtQueryEaFile`,
  `NtRemoveIoCompletionEx`, `NtSetTimer`…): leen el byte bajo y no tienen el problema.
  Prueba de regresión: `engine/tests/wmiprobe.c`.

## Actualizar versiones

Cambia la URL en `versions.env`, deja el SHA-256 vacío, ejecuta `fetch` y copia el hash que muestra
el error. Si cambias de versión de CrossOver, comprueba que los parches se apliquen.
