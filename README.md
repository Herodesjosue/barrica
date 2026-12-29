# Barrica

Lanzador gratuito de juegos de Windows para Mac con Apple Silicon, escrito en Swift sobre Wine.
No usa servicios de pago: el motor se compila del código LGPL que CodeWeavers publica de
CrossOver, y D3DMetal lo importa cada usuario desde el Game Porting Toolkit de Apple.

> Estado: primera versión funcional (app, CLI y motor). Probado en un Mac con M4 y macOS 27.0.1.

## Cómo funciona

```
Barrica.app (SwiftUI)        barrica (CLI)
          └──────────┬──────────┘
             BarricaKit (Swift 6)
   ├─ Motores   Wine x86_64 + WoW64 del árbol FOSS de CrossOver 26.3.0 (engine/)
   ├─ Botellas  un prefijo de Wine (disco C:) por botella
   ├─ Gráficos  D3DMetal · DXMT · DXVK-macOS · WineD3D, elegible por juego
   └─ Lanzador  Process → wine, con entorno, límites de archivos y logs
                        │
                Rosetta 2 → Metal → GPU
```

La capa gráfica se elige por proceso con `WINEDLLPATH_PREPEND`, un parche de pocas líneas
sobre Wine (`engine/patches/`): el lanzador antepone la carpeta de D3DMetal, DXMT o DXVK sin
copiar DLLs en la botella. D3DMetal se activa además con `CX_APPLEGPTK_LIBD3DSHARED_PATH`,
la variable que ya lee el ntdll de CrossOver.

| API del juego | Capa | Nota |
|---|---|---|
| DirectX 12 | D3DMetal | Única opción estable; solo 64 bits |
| DirectX 11/10 | D3DMetal o DXMT | `auto` usa D3DMetal en 64 bits y DXMT en 32 bits |
| DirectX 11/10 (respaldo) | DXVK-macOS 1.10.3 | Sobre MoltenVK |
| DirectX 9 y anteriores | WineD3D | OpenGL 4.1 |

## Requisitos

- Mac con Apple Silicon y macOS 14 o posterior (probado en macOS 27; en macOS 26+ adopta Liquid Glass de forma nativa).
- Rosetta 2: `softwareupdate --install-rosetta --agree-to-license`.
- Xcode 26 o posterior (Swift 6) para compilar.
- Unos 15 GB libres si vas a compilar el motor desde cero (queda en `~/Library/Developer/Barrica`).

## Descarga e instalación

### 1. Descargar el código

```bash
git clone https://github.com/Herodesjosue/barrica.git
cd barrica
```

### 2. Instalar Rosetta 2 (si aún no lo tienes)

```bash
softwareupdate --install-rosetta --agree-to-license
```

### 3. Compilar e instalar Barrica en Aplicaciones

```bash
# Empaqueta Barrica.app (app visual + CLI interna + icono)
scripts/bundle-app.sh

# Instala la app en tu carpeta de Aplicaciones
cp -R build/Barrica.app /Applications/Barrica.app

# Abre Barrica
open -a Barrica
```

*(Opcional)* Si también quieres usar el comando `barrica` desde cualquier terminal:

```bash
ln -sf /Applications/Barrica.app/Contents/Resources/barrica /usr/local/bin/barrica
```

### 4. Instalar un motor de Wine

Barrica necesita un motor para ejecutar aplicaciones de Windows. Tienes dos opciones:

- **Opción A — Compilar el motor propio de Barrica (recomendada):**
  ```bash
  # Se ejecuta una sola vez; tarda un rato y genera un .tar.xz en ~/Library/Developer/Barrica/engine-build/out/
  engine/build-engine.sh
  ```
  Luego instálalo desde la pestaña **Motores** de la app (botón `+`) o por terminal:
  ```bash
  barrica engine install ~/Library/Developer/Barrica/engine-build/out/barrica-wine-26.3.0-1.tar.xz
  ```
- **Opción B — Usar un Wine que ya tengas instalado:**
  Desde la pestaña **Motores** pulsa el icono de enlace para registrar una carpeta que contenga `bin/wine` (por ejemplo, el motor de Whisky), o por terminal:
  ```bash
  barrica engine register "<carpeta con bin/wine>"
  ```

### 5. Crear tu primera botella y lanzar un juego

Puedes hacer todo desde la app (**Botellas** → `+` para crear una botella, **Biblioteca** → `+` para añadir cualquier `.exe`), o desde la terminal:

```bash
# Crear una botella de Windows 10
barrica bottle create Juegos --windows win10

# (Opcional, para DirectX 12) importar D3DMetal
# Descarga «Evaluation environment for Windows games» con tu Apple ID gratuito:
# https://developer.apple.com/download/all/?q=game%20porting%20toolkit
barrica gptk import ~/Downloads/Evaluation_environment_for_Windows_games_3.0.dmg --accept-license

# Añadir y lanzar un juego o aplicación .exe
barrica game add "Mi juego" --bottle Juegos --exe "/ruta/al/juego.exe"
barrica play "Mi juego"          # --dry-run muestra la capa gráfica y el entorno sin lanzar
```

## Otros comandos útiles

```bash
barrica doctor                              # Rosetta, motores, D3DMetal, límites
barrica compat list                         # perfiles de compatibilidad automática (CompatDB)
barrica compat update                       # actualiza compatdb.json desde GitHub
barrica recipe list                         # recetas de dependencias (Visual C++, Steam, Epic, etc.)
barrica recipe install Juegos vcrun2022-x64 # instala Visual C++ 2015–2022 en una botella
barrica engine available                    # lista motores precompilados en GitHub Releases
barrica engine download                     # descarga, verifica SHA-256 e instala el último motor
barrica steam install Juegos                # Steam para Windows con el arreglo de la ventana negra
barrica run Juegos ~/Downloads/setup.exe    # instaladores y .exe sueltos
barrica wine Juegos winecfg                 # herramientas de Wine
barrica bottle set Juegos --graphics dxmt --avx true --hud true
barrica engine register "<carpeta con bin/wine>"   # usar un Wine que ya tengas (p. ej. el de Whisky)
barrica update-check                        # comprueba si hay una nueva versión de Barrica
```

### Soporte de vídeos y cinemáticas (GStreamer / Media Foundation)

Juegos modernos basados en Media Foundation (como *Resident Evil 2 / 3 Remake* u otros títulos AAA)
necesitan **GStreamer** para reproducir vídeos de introducción y cinemáticas sin saltarlos:

1. Instala los dos paquetes oficiales universales de **GStreamer para macOS** desde
   [gstreamer.freedesktop.org/download/#macos](https://gstreamer.freedesktop.org/download/#macos):
   - Runtime (`gstreamer-1.0-<versión>-universal.pkg`)
   - Desarrollo (`gstreamer-1.0-devel-<versión>-universal.pkg`, necesario solo si compilas el motor)
   Ambos se instalan en `/Library/Frameworks/GStreamer.framework`.
2. Compila o recompila el motor con GStreamer habilitado:
   ```bash
   CLEAN=1 WITH_GSTREAMER=1 engine/build-engine.sh wine bundle
   barrica engine install ~/Library/Developer/Barrica/engine-build/stage/barrica-wine-26.3.0-1
   ```

Los datos viven en `~/Library/Application Support/Barrica` y los logs en `~/Library/Logs/Barrica`
(`BARRICA_HOME` cambia la raíz, útil para pruebas).

### Comprobar las capas gráficas

`engine/tests/probe-backends.sh <botella> [wined3d dxmt dxvk d3dmetal]` compila `d3dprobe.exe`
(32 y 64 bits), lo ejecuta con cada capa y muestra qué DLL tiene cargadas el proceso. Resultado con el
motor 26.3.0-1 en un M4:

| Capa | D3D11 | D3D12 | DLL cargada |
|---|---|---|---|
| WineD3D | nivel 9_3 | sí (vkd3d) | integrada en el motor |
| DXMT | nivel 11_0 (32 y 64 bits) | no | `lib/barrica/dxmt` + `winemetal` |
| DXVK | nivel 11_0 (32 y 64 bits) | sí (vkd3d) | `lib/barrica/dxvk` |
| D3DMetal | nivel 11_0, «AMD Compatibility Mode» | sí | `GPTK/<versión>` |

Pruebas de BarricaKit: `swift test`.

## Ajustes que aplica el lanzador

- **msync** por defecto: macOS arranca las apps con 256 descriptores de archivo y esync se queda corto.
  Además el lanzador sube `RLIMIT_NOFILE` antes de lanzar Wine.
- **AVX** (`ROSETTA_ADVERTISE_AVX=1`) por juego: Rosetta ejecuta AVX2 pero no lo anuncia, y algunos
  juegos no arrancan sin verlo.
- **Metal 4 en D3DMetal** apagado por defecto (`D3DM_MTL4=0`): con GPTK 4 beta en macOS 27 da cierres silenciosos.
- **Steam**: su interfaz (Chromium) se compone en un proceso GPU aparte que pinta en una ventana de otro
  proceso, y Wine en macOS no muestra eso: la ventana sale negra. El motor inyecta `--in-process-gpu` al
  webhelper (`BARRICA_EXTRA_ARGS`, parche 0002, porque Steam no deja pasar esa opción) y se pone
  `GPUAccelWebViewsV3=0`. Los juegos lanzados desde Steam conservan la capa de la botella.
  `barrica steam fix <botella>` (o «Reparar Steam» en la app) lo aplica a un Steam instalado a mano.
- Wine se lanza directamente (no por `/bin/sh`), porque SIP borra las variables `DYLD_*` de los procesos protegidos.

## Límites conocidos

- **Anti-cheat de kernel**: Valorant, LoL, Fortnite, Apex, Call of Duty, Battlefield 6, EA FC,
  Rainbow Six Siege, Destiny 2, GTA Online o Rust no funcionan con Wine en Mac, y no tiene arreglo.
- **Rosetta**: macOS 27 es la última versión con Rosetta de uso general. En macOS 28 Apple solo
  mantendrá una parte para juegos antiguos y no ha dicho si cubre a Wine. El motor es x86_64; el plan
  es pasar a un motor ARM64 con FEX cuando llegue a Wine upstream (ver `docs/PROPUESTA.md`).
- **Tiendas**: Steam para Windows se rompe a veces con sus actualizaciones; GOG Galaxy no funciona (usa los
  instaladores offline de GOG); para Epic es mejor Legendary.
- **Steam** necesita el motor con los parches 0002 y 0003: sin el 0002 la ventana sale negra y sin el
  0003 se queda en el inicio de sesión sin conectar.
- **Vídeos / cinemáticas (Media Foundation):** requieren compilar el motor con `WITH_GSTREAMER=1` y tener
  instalado `GStreamer.framework` (ver sección de GStreamer arriba).

## Licencias

El código de Barrica es MIT (`LICENSE`). El motor empaqueta software de terceros con sus licencias en
`LICENSES/` dentro del motor, y `LICENSES/SOURCES.md` enlaza el código fuente exacto de cada pieza.
D3DMetal pertenece a Apple: Barrica no lo incluye ni lo modifica.

Referencias de diseño (sin copiar código): Whisky, Highball, Silo, los builds de Gcenx, DXMT y DXVK-macOS.
