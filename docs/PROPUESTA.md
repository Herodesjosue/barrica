# Propuesta técnica de Barrica

Investigación verificada el 20/10/2026: 4 investigadores y 4 verificadores adversariales,
unas 950 consultas a fuentes primarias. Aquí quedan las conclusiones que sostienen el diseño
y sus fuentes.

## 1. Por qué un motor propio

- **Whisky está abandonado.** Aviso de fin el 9/4/2025, archivado el 11/5/2025. Su servidor de
  runtime (`data.getwhisky.app`) da 404: una instalación nueva no puede bajar su Wine.
  <https://github.com/Whisky-App/Whisky>
- **Homebrew ya no instala Wine.** El 1/9/2026 desactivó `wine-stable`, `wine@devel` y
  `wine@staging` por no pasar Gatekeeper, y Homebrew 5 retiró `--no-quarantine`.
  <https://formulae.brew.sh/api/cask/wine-stable.json> · <https://brew.sh/2025/11/12/homebrew-5.0.0/>
- **El Wine estándar no ejecuta D3DMetal.** Desde Wine 11, macOS intercambia `%gs` en el
  dispatcher de syscalls y el unwinder no llama a personality routines de módulos del sistema;
  D3DMetal muere. Además DXMT necesita que `winemac.so` exporte `macdrv_functions`.
  <https://github.com/frankea/Whisky/issues/163> · <https://github.com/3Shain/dxmt/wiki>
- **El árbol FOSS de CrossOver sí lo trae.** CodeWeavers publica `crossover-sources-26.3.0.tar.gz`
  (21/7/2026, Wine 11.0) bajo LGPL. Comprobado en el código: `ntdll` carga D3DMetal con
  `CX_APPLEGPTK_LIBD3DSHARED_PATH` y `winemac.drv/d3dmetal.c` exporta `macdrv_functions`.
  <https://media.codeweavers.com/pub/crossover/source/>

Lo único que falta en ese árbol es la forma de anteponer rutas de DLL: CrossOver lo hace desde
`cxcompatdb.so`, que es cerrado. Barrica lo resuelve con `WINEDLLPATH_PREPEND`
(`engine/patches/0001-ntdll-add-WINEDLLPATH_PREPEND.patch`).

## 2. Capas gráficas

| Capa | Versión | Licencia | Cubre |
|---|---|---|---|
| D3DMetal (Apple) | 3.0 estable (12/2025), 4.0 beta (WWDC26) | Apple EA18380 | D3D11/D3D12, solo 64 bits |
| DXMT | v0.80 (23/4/2026), la última MIT | MIT (después LGPL-2.1+) | D3D10/D3D11, 32 y 64 bits |
| DXVK-macOS | 1.10.3 (congelado) | zlib | D3D10/D3D11 sobre MoltenVK |
| WineD3D | la del motor | LGPL | D3D9 y anteriores (OpenGL 4.1) |

- DXVK 2.x/3.x y vkd3d-proton no funcionan sobre MoltenVK 1.4.2: faltan `robustBufferAccess2`,
  `nullDescriptor`, transform feedback y geometry shaders. <https://github.com/KhronosGroup/MoltenVK/issues/1588>
- **Licencia de D3DMetal:** uso «for the sole purpose of developing, testing, or evaluating video
  games», sin modificarlo; redistribución solo sin fines comerciales. Jugar como usuario final queda en
  zona gris. Por eso Barrica no lo incluye: lo importa del .dmg que baja cada usuario con su Apple ID.
- Los `d3d10.dll/.so` de D3DMetal son stubs y se descartan al importar, igual que hace el port de MacPorts.

## 3. Rosetta y el futuro

- Apple: Rosetta «will be available through macOS 27 — as a general-purpose tool». Desde macOS 28 solo
  queda «a subset … aimed at supporting older unmaintained gaming titles». No dice si cubre a Wine.
  <https://support.apple.com/102527> · <https://developer.apple.com/news/?id=w5ngl9k2>
- Rosetta ejecuta AVX/AVX2 (no AVX-512) pero solo lo anuncia con `ROSETTA_ADVERTISE_AVX=1`.
- **ARM64 nativo:** CrossOver Preview (31/7/2026) usa FEX vía ARM64EC y necesita macOS 26.5 y el
  entitlement `com.apple.developer.cross-architecture-support` (la variante `-unmanaged` es para cuentas
  gratuitas). Aún no está en Wine upstream.
  <https://list.winehq.org/hyperkitty/list/wine-devel@list.winehq.org/thread/CKG5CEN2BE5VRXZ7O7NX4YUSBH3247WH/>

**Consecuencia para el diseño:** el motor es una pieza intercambiable (`barrica-engine.json` con sus
capacidades), para poder cambiar a un motor ARM64 sin tocar la app.

## 4. Compatibilidad

- Anti-cheat de kernel y EAC/BattlEye solo para Linux: no funcionan en Mac.
  <https://areweanticheatyet.com>
- Steam para Windows: la ventana sale negra con cualquier capa (DXMT, D3DMetal, WineD3D), con GPU o sin
  ella, porque Chromium compone en su proceso GPU y presenta en una ventana de otro proceso, y winemac no
  muestra eso (DXMT #141). Arreglo comprobado en el M4 del usuario (20/10/2026): `--in-process-gpu`
  inyectado al webhelper con el parche 0002 (`BARRICA_EXTRA_ARGS`) + `GPUAccelWebViewsV3=0`.
- Rendimiento documentado en M4 base: Elden Ring 900p/alto a 50–60 fps; Helldivers 2 800p/bajo a ~40 fps.
  <https://macgamingdb.app>
- Mandos Xbox: sin SDL2, Wine los ignora en macOS (el motor incluye SDL2).
- Game Mode: macOS no lo activa para un loader de Wine suelto; hace falta un .app con
  `LSApplicationCategoryType` de juegos.

## 5. Hoja de ruta

| Fase | Contenido | Estado |
|---|---|---|
| 0 | BarricaKit, CLI, app SwiftUI, botellas, biblioteca, logs | Hecho |
| 1 | Motor propio desde CrossOver 26.3 con parche `WINEDLLPATH_PREPEND` | Hecho |
| 2 | Selección de capa por juego (D3DMetal/DXMT/DXVK/WineD3D), importador de GPTK | Hecho |
| 3 | Steam con arreglos; Game Mode (loader en .app); GStreamer; recetas por juego | En curso |
| 4 | Motor ARM64 (FEX/ARM64EC) antes de macOS 28 | Pendiente de Wine upstream |

## 6. Proyectos de referencia

- Highball (Swift, GPL-3.0): el más parecido; elige capa por juego. <https://github.com/gauthierpiarrette/highball>
- Silo (Swift, LGPL-2.1+): importa GPTK del .dmg y verifica Wine con SHA-256. <https://github.com/mikaelhug/Silo>
- frankea/Whisky (GPL-3.0): fork activo de Whisky. <https://github.com/frankea/Whisky>
- Builds de Wine de Gcenx: <https://github.com/Gcenx/macOS_Wine_builds>

Barrica no copia código de estos proyectos (son GPL); se usaron como referencia de diseño.
