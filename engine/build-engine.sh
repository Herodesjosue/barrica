#!/bin/bash
# Compila el motor de Barrica: Wine x86_64 con WoW64 (32 y 64 bits) a partir del árbol
# LGPL de CrossOver, con sus dependencias, wine-mono, wine-gecko, DXMT y DXVK-macOS.
#
# Uso:   engine/build-engine.sh [paso ...]
# Pasos: fetch tools deps wine bundle package   (sin argumentos: todos, en ese orden)
#
# Variables:
#   BARRICA_BUILD_DIR  carpeta de trabajo (por defecto ~/Library/Developer/Barrica/engine-build)
#   JOBS               procesos de make en paralelo (por defecto, núcleos del Mac)
#   CLEAN=1            borra el árbol de compilación de Wine antes de configurar
#
# Xcode 27 solo trae compiladores arm64, así que el binario x86_64 se genera con
# "clang -arch x86_64" desde un shell x86_64 (arch -x86_64): uname devuelve x86_64 y los
# programas de prueba de configure corren con Rosetta.

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=versions.env
source "$HERE/versions.env"

BUILD_ROOT="${BARRICA_BUILD_DIR:-$HOME/Library/Developer/Barrica/engine-build}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
DL="$BUILD_ROOT/downloads"
SRC="$BUILD_ROOT/src"
TOOLS="$BUILD_ROOT/tools"
DEPS="$BUILD_ROOT/deps"
WINE_SRC="$SRC/crossover-${ENGINE_VERSION%-*}/wine"
WINE_BUILD="$BUILD_ROOT/build-wine"
STAGE="$BUILD_ROOT/stage"
OUT="$BUILD_ROOT/out"
ENGINE_ID="$ENGINE_NAME-$ENGINE_VERSION"
ENGINE_DIR="$STAGE/$ENGINE_ID"

# PATH limpio: nada de /opt/homebrew, para no mezclar librerías arm64 en la compilación x86_64.
BASE_PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export MACOSX_DEPLOYMENT_TARGET

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# Ejecuta un comando en un shell x86_64 con el entorno de compilación de dependencias.
x86() {
    arch -x86_64 /usr/bin/env \
        PATH="$TOOLS/bin:$BASE_PATH" \
        CC="clang -arch x86_64" \
        CXX="clang++ -arch x86_64" \
        OBJC="clang -arch x86_64" \
        CFLAGS="-O2" \
        CXXFLAGS="-O2" \
        CPPFLAGS="-I$DEPS/include" \
        LDFLAGS="-L$DEPS/lib -Wl,-headerpad_max_install_names" \
        PKG_CONFIG="$TOOLS/bin/pkgconf" \
        PKG_CONFIG_LIBDIR="$DEPS/lib/pkgconfig" \
        MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
        "$@"
}

url_of()  { local v="${1}_URL";    printf '%s' "${!v}"; }
sha_of()  { local v="${1}_SHA256"; printf '%s' "${!v}"; }
file_of() { printf '%s/%s' "$DL" "$(basename "$(url_of "$1")")"; }

# Descomprime un archivo de downloads en una carpeta. El sello guarda su SHA-256: si se cambia
# la versión en versions.env, se vuelve a descomprimir.
unpack() {
    local id="$1" dest="$2"
    if [ "$(cat "$dest/.barrica-unpacked" 2>/dev/null)" != "$(sha_of "$id")" ]; then
        rm -rf "$dest"; mkdir -p "$dest"
        tar -xf "$(file_of "$id")" -C "$dest"
        sha_of "$id" > "$dest/.barrica-unpacked"
    fi
}

# configure + make + make install de un paquete autotools. El sello guarda el SHA-256 de la fuente:
# con otra versión se recompila.
autotools_build() {
    local id="$1" dir="$2" runner="$3"; shift 3
    local name; name="$(echo "$id" | tr '[:upper:]' '[:lower:]')"
    local stamp="$BUILD_ROOT/stamps/$name"
    if [ "$(cat "$stamp" 2>/dev/null)" = "$(sha_of "$id")" ]; then echo "   $name: ya compilado"; return; fi
    log "Compilando $name"
    (
        cd "$dir"
        $runner ./configure "$@"
        $runner make -j"$JOBS"
        $runner make install
    ) > "$BUILD_ROOT/logs/$name.log" 2>&1 || die "falló $name (ver $BUILD_ROOT/logs/$name.log)"
    mkdir -p "$BUILD_ROOT/stamps"; sha_of "$id" > "$stamp"
}

native() { /usr/bin/env PATH="$TOOLS/bin:$BASE_PATH" "$@"; }

step_fetch() {
    log "Descargando y verificando fuentes"
    mkdir -p "$DL"
    local id url file want got
    for id in $SOURCES; do
        url="$(url_of "$id")"; file="$(file_of "$id")"; want="$(sha_of "$id")"
        if [ ! -f "$file" ]; then
            echo "   bajando $(basename "$file")"
            curl -fL --retry 5 -C - -o "$file.part" "$url"
            mv "$file.part" "$file"
        fi
        got="$(shasum -a 256 "$file" | cut -d' ' -f1)"
        [ "$got" = "$want" ] || die "$id: SHA-256 no coincide ($got). Borra $file o corrige versions.env"
        echo "   ok  $(basename "$file")"
    done
}

step_tools() {
    log "Herramientas de compilación (arm64): bison y pkgconf"
    mkdir -p "$TOOLS" "$BUILD_ROOT/logs"
    unpack BISON "$SRC/bison"
    autotools_build BISON "$SRC/bison/bison-3.8.2" native --prefix="$TOOLS" --disable-nls
    unpack PKGCONF "$SRC/pkgconf"
    autotools_build PKGCONF "$SRC/pkgconf/pkgconf-2.5.1" native --prefix="$TOOLS"
    ln -sf pkgconf "$TOOLS/bin/pkg-config"
    unpack LLVM_MINGW "$SRC/llvm-mingw"
    "$SRC"/llvm-mingw/llvm-mingw-*/bin/x86_64-w64-mingw32-clang --version | head -1
}

step_deps() {
    log "Dependencias x86_64 (Rosetta)"
    arch -x86_64 /usr/bin/true || die "Rosetta 2 no está instalado: softwareupdate --install-rosetta"
    mkdir -p "$DEPS/lib" "$BUILD_ROOT/logs"

    unpack GMP "$SRC/gmp"
    # Triplete genérico: si no, gmp elige ensamblador según la CPU que anuncia Rosetta.
    autotools_build GMP "$SRC/gmp/gmp-6.3.0" x86 --prefix="$DEPS" --enable-shared --disable-static \
        --build=x86_64-apple-darwin --host=x86_64-apple-darwin

    unpack NETTLE "$SRC/nettle"
    autotools_build NETTLE "$SRC/nettle/nettle-3.10.2" x86 --prefix="$DEPS" --libdir="$DEPS/lib" \
        --enable-shared --disable-static --disable-documentation --disable-openssl

    unpack GNUTLS "$SRC/gnutls"
    autotools_build GNUTLS "$SRC/gnutls/gnutls-3.8.13" x86 --prefix="$DEPS" --enable-shared --disable-static \
        --disable-doc --disable-manpages --disable-tests --disable-tools --disable-cxx --disable-guile \
        --disable-nls --disable-libdane --disable-openssl-compatibility --without-p11-kit \
        --with-included-libtasn1 --with-included-unistring --without-idn --without-zstd \
        --without-brotli --without-tpm --without-tpm2 --without-leancrypto

    unpack FREETYPE "$SRC/freetype"
    autotools_build FREETYPE "$SRC/freetype/freetype-2.15.0" x86 --prefix="$DEPS" --enable-shared --disable-static \
        --with-png=no --with-harfbuzz=no --with-brotli=no --with-bzip2=yes --with-zlib=yes

    unpack SDL2 "$SRC/sdl2"
    autotools_build SDL2 "$SRC/sdl2/SDL2-2.32.10" x86 --prefix="$DEPS" --enable-shared --disable-static \
        --without-x --disable-video-x11 --disable-video-wayland --disable-video-vulkan

    unpack MOLTENVK "$SRC/moltenvk"
    cp -f "$SRC/moltenvk/MoltenVK/MoltenVK/dynamic/dylib/macOS/libMoltenVK.dylib" "$DEPS/lib/"
}

step_wine() {
    log "Wine (CrossOver ${ENGINE_VERSION%-*}) x86_64 + i386 (WoW64)"
    # El sello guarda el hash de las fuentes y de los parches: si cambia un parche se vuelve a
    # extraer y a configurar desde cero.
    local patch_hash
    patch_hash="$( (sha_of CROSSOVER; cat "$HERE"/patches/*.patch) | shasum -a 256 | cut -d' ' -f1)"
    if [ "${CLEAN:-0}" = 1 ] || [ "$(cat "$WINE_SRC/.barrica-patched" 2>/dev/null)" != "$patch_hash" ]; then
        rm -rf "$(dirname "$WINE_SRC")" "$WINE_BUILD"; mkdir -p "$(dirname "$WINE_SRC")"
        tar -xzf "$(file_of CROSSOVER)" -C "$(dirname "$WINE_SRC")" --strip-components=1 sources/wine
        [ -x "$WINE_SRC/configure" ] || die "no se encontró sources/wine en el tarball de CrossOver"
        local p
        for p in "$HERE"/patches/*.patch; do
            echo "   parche $(basename "$p")"
            patch -d "$WINE_SRC" -p1 --forward < "$p" > /dev/null
        done
        echo "$patch_hash" > "$WINE_SRC/.barrica-patched"
    fi

    # llvm-mingw trae su propio "clang": va al final del PATH y el compilador del host se llama
    # por ruta absoluta. Wine encuentra los de mingw por su prefijo (x86_64-w64-mingw32-clang).
    local mingw
    mingw="$(echo "$SRC"/llvm-mingw/llvm-mingw-*/bin)"
    [ -x "$mingw/i686-w64-mingw32-clang" ] || die "falta llvm-mingw (paso tools)"

    [ "${CLEAN:-0}" = 1 ] && rm -rf "$WINE_BUILD"
    mkdir -p "$WINE_BUILD" "$BUILD_ROOT/logs"
    cd "$WINE_BUILD"

    # El compilador de Xcode 27 trata como error varias advertencias que el árbol de Wine aún dispara.
    local host_cflags="-O2 -Wno-deprecated-declarations -Wno-format -Wno-error=incompatible-function-pointer-types -Wno-error=int-conversion -Wno-error=incompatible-pointer-types"
    # Las librerías de unix (lib/wine/x86_64-unix) buscan dependencias en lib/; el binario wine en ../lib.
    local ldflags="-L$DEPS/lib -Wl,-headerpad_max_install_names -Wl,-rpath,@loader_path/../../ -Wl,-rpath,@loader_path/../lib"

    # pipe2 existe en el SDK de macOS 27 pero no en macOS 14–26: si configure lo detecta, ntdll lo
    # llama sin comprobar y Wine se cae al arrancar en esos sistemas (ac_cv_func_pipe2=no).
    # OpenGL no se fuerza con --with-opengl: en macOS winemac.drv usa CGL, y el check de EGL
    # (solo para X11/Wayland) haría fallar configure.
    # GStreamer (opcional, para cinemáticas y vídeos dentro de juegos):
    # activa WITH_GSTREAMER=1 teniendo instalado GStreamer.framework (x86_64/universal) en /Library/Frameworks.
    local gst_flag="--without-gstreamer"
    local pkg_libdir="$DEPS/lib/pkgconfig"
    local extra_cppflags=""
    local extra_ldflags=""
    if [ "${WITH_GSTREAMER:-0}" = 1 ]; then
        local gst_fw="/Library/Frameworks/GStreamer.framework/Versions/1.0"
        [ -d "$gst_fw/lib/pkgconfig" ] || die "WITH_GSTREAMER=1 requiere GStreamer.framework en /Library/Frameworks"
        gst_flag="--with-gstreamer"
        pkg_libdir="$pkg_libdir:$gst_fw/lib/pkgconfig"
        extra_cppflags=" -I$gst_fw/include"
        extra_ldflags=" -L$gst_fw/lib -Wl,-rpath,$gst_fw/lib"
        log "GStreamer habilitado desde $gst_fw"
    fi

    if [ ! -f Makefile ]; then
        log "configure"
        arch -x86_64 /usr/bin/env PATH="$TOOLS/bin:$BASE_PATH:$mingw" \
            "$WINE_SRC/configure" \
            --prefix="$ENGINE_DIR" \
            --enable-archs=i386,x86_64 \
            --disable-tests \
            --with-mingw \
            --with-coreaudio --with-cups --with-freetype --with-gnutls --with-opencl \
            --with-sdl --with-vulkan --with-unwind "$gst_flag" \
            --without-alsa --without-capi --without-dbus --without-ffmpeg --without-fontconfig \
            --without-gphoto --without-gssapi --without-inotify --without-krb5 \
            --without-netapi --without-oss --without-pcap --without-pulse --without-sane \
            --without-udev --without-usb --without-v4l2 --without-wayland --without-x \
            CC="/usr/bin/clang -arch x86_64" CXX="/usr/bin/clang++ -arch x86_64" OBJC="/usr/bin/clang -arch x86_64" \
            CFLAGS="$host_cflags" OBJCFLAGS="$host_cflags" CROSSCFLAGS="-O2" \
            CPPFLAGS="-I$DEPS/include$extra_cppflags" LDFLAGS="$ldflags$extra_ldflags" \
            BISON="$TOOLS/bin/bison" \
            PKG_CONFIG="$TOOLS/bin/pkgconf" PKG_CONFIG_LIBDIR="$pkg_libdir" \
            ac_cv_func_pipe2=no \
            > "$BUILD_ROOT/logs/wine-configure.log" 2>&1 \
            || { tail -30 "$BUILD_ROOT/logs/wine-configure.log"; die "falló configure de Wine"; }

        # Sin freetype o gnutls el motor no sirve para juegos (texto y TLS); mejor parar aquí.
        grep -E "won't be supported|not found" "$BUILD_ROOT/logs/wine-configure.log" | sed 's/^/   aviso: /' || true
        grep -qE "^configure: .*FreeType.*won't be supported" "$BUILD_ROOT/logs/wine-configure.log" && die "Wine no encontró FreeType"
        grep -qE "^configure: .*GnuTLS.*won't be supported|libgnutls.*not found" "$BUILD_ROOT/logs/wine-configure.log" && die "Wine no encontró GnuTLS"
    fi

    log "make -j$JOBS (tarda; log en $BUILD_ROOT/logs/wine-make.log)"
    arch -x86_64 /usr/bin/env PATH="$TOOLS/bin:$BASE_PATH:$mingw" make -j"$JOBS" \
        > "$BUILD_ROOT/logs/wine-make.log" 2>&1 \
        || { grep -E "error:|Error [0-9]" "$BUILD_ROOT/logs/wine-make.log" | head -30; die "falló make de Wine"; }

    log "Instalando en $ENGINE_DIR"
    rm -rf "$ENGINE_DIR"
    arch -x86_64 /usr/bin/env PATH="$TOOLS/bin:$BASE_PATH:$mingw" make install-lib \
        > "$BUILD_ROOT/logs/wine-install.log" 2>&1 || die "falló make install-lib"
}

# Copia una dylib de deps al motor con su nombre de instalación y la deja relocalizable.
bundle_dylib() {
    local src="$1" leaf dep
    leaf="$(basename "$(otool -D "$src" | tail -1)")"
    cp -fL "$src" "$ENGINE_DIR/lib/$leaf"
    chmod u+w "$ENGINE_DIR/lib/$leaf"
    install_name_tool -id "@rpath/$leaf" "$ENGINE_DIR/lib/$leaf" 2>/dev/null
    for dep in $(otool -L "$ENGINE_DIR/lib/$leaf" | awk 'NR>1 {print $1}' | grep "^$DEPS/lib/" || true); do
        install_name_tool -change "$dep" "@loader_path/$(basename "$dep")" "$ENGINE_DIR/lib/$leaf" 2>/dev/null
    done
}

step_bundle() {
    log "Empaquetando el motor"
    [ -x "$ENGINE_DIR/bin/wine" ] || die "falta $ENGINE_DIR/bin/wine (paso wine)"

    local lib
    for lib in libgmp.10 libnettle.8 libhogweed.6 libgnutls.30 libfreetype.6 libSDL2-2.0.0; do
        bundle_dylib "$DEPS/lib/$lib.dylib"
    done
    cp -f "$DEPS/lib/libMoltenVK.dylib" "$ENGINE_DIR/lib/"

    # Ninguna librería del motor puede enlazar contra la carpeta de compilación.
    local f dep machos
    machos="$(find "$ENGINE_DIR/bin" "$ENGINE_DIR/lib" -maxdepth 3 -type f \( -name '*.so' -o -name '*.dylib' -o -path '*/bin/*' \))"
    while IFS= read -r f; do
        for dep in $(otool -L "$f" 2>/dev/null | awk 'NR>1 {print $1}' | grep "^$DEPS/lib/" || true); do
            install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$f" 2>/dev/null
        done
    done <<< "$machos"
    if echo "$machos" | xargs otool -L 2>/dev/null | grep -F "$DEPS/lib/" > /dev/null; then
        die "quedan librerías enlazadas contra $DEPS"
    fi

    # wine-mono y wine-gecko: Wine los busca ya descomprimidos en share/wine/{mono,gecko}.
    mkdir -p "$ENGINE_DIR/share/wine/mono" "$ENGINE_DIR/share/wine/gecko"
    tar -xf "$(file_of MONO)" -C "$ENGINE_DIR/share/wine/mono"
    tar -xf "$(file_of GECKO_X86)" -C "$ENGINE_DIR/share/wine/gecko"
    tar -xf "$(file_of GECKO_X64)" -C "$ENGINE_DIR/share/wine/gecko"

    # DXMT: winemetal.{dll,so} va en el árbol de Wine (enlaza con @loader_path/winemac.so);
    # d3d11/dxgi/d3d10core van aparte y el lanzador los antepone con WINEDLLPATH_PREPEND.
    local tmp; tmp="$(mktemp -d)"
    tar -xzf "$(file_of DXMT)" -C "$tmp"
    local dxmt; dxmt="$(echo "$tmp"/v*)"
    cp -f "$dxmt/x86_64-unix/winemetal.so" "$ENGINE_DIR/lib/wine/x86_64-unix/"
    cp -f "$dxmt/x86_64-windows/winemetal.dll" "$ENGINE_DIR/lib/wine/x86_64-windows/"
    cp -f "$dxmt/i386-windows/winemetal.dll" "$ENGINE_DIR/lib/wine/i386-windows/"
    mkdir -p "$ENGINE_DIR/lib/barrica/dxmt/x86_64-windows" "$ENGINE_DIR/lib/barrica/dxmt/i386-windows"
    find "$dxmt/x86_64-windows" -name '*.dll' ! -name winemetal.dll -exec cp -f {} "$ENGINE_DIR/lib/barrica/dxmt/x86_64-windows/" \;
    find "$dxmt/i386-windows" -name '*.dll' ! -name winemetal.dll -exec cp -f {} "$ENGINE_DIR/lib/barrica/dxmt/i386-windows/" \;

    tar -xzf "$(file_of DXVK)" -C "$tmp"
    local dxvk; dxvk="$(echo "$tmp"/dxvk-*)"
    mkdir -p "$ENGINE_DIR/lib/barrica/dxvk"
    cp -R "$dxvk/x86_64-windows" "$dxvk/i386-windows" "$ENGINE_DIR/lib/barrica/dxvk/"
    rm -rf "$tmp"

    # Licencias y procedencia (LGPL: hay que poder llegar al código fuente exacto).
    mkdir -p "$ENGINE_DIR/LICENSES"
    cp -f "$WINE_SRC/COPYING.LIB" "$ENGINE_DIR/LICENSES/wine-COPYING.LIB"
    cp -f "$WINE_SRC/LICENSE" "$ENGINE_DIR/LICENSES/wine-LICENSE"
    cp -f "$SRC/gnutls/gnutls-3.8.13/COPYING.LESSERv2" "$ENGINE_DIR/LICENSES/gnutls-COPYING.LESSERv2" 2>/dev/null || true
    cp -f "$SRC/freetype/freetype-2.15.0/LICENSE.TXT" "$ENGINE_DIR/LICENSES/freetype-LICENSE.TXT" 2>/dev/null || true
    cp -f "$SRC/sdl2/SDL2-2.32.10/LICENSE.txt" "$ENGINE_DIR/LICENSES/SDL2-LICENSE.txt" 2>/dev/null || true
    {
        echo "# Fuentes de $ENGINE_ID"
        echo
        local id
        for id in $SOURCES; do echo "- $id: $(url_of "$id") (sha256 $(sha_of "$id"))"; done
        echo
        echo "Parches de Barrica sobre Wine: engine/patches/ en https://github.com/Herodesjosue/barrica"
    } > "$ENGINE_DIR/LICENSES/SOURCES.md"

    local wine_version
    wine_version="$(arch -x86_64 "$ENGINE_DIR/bin/wine" --version 2>/dev/null || echo unknown)"
    cat > "$ENGINE_DIR/barrica-engine.json" <<EOF
{
  "schema": 1,
  "id": "$ENGINE_ID",
  "name": "Barrica Wine",
  "version": "$ENGINE_VERSION",
  "wineVersion": "$wine_version",
  "base": "crossover-sources-${ENGINE_VERSION%-*}",
  "arch": "x86_64",
  "wow64": true,
  "wineBinary": "bin/wine",
  "wineserverBinary": "bin/wineserver",
  "features": ["d3dmetal", "dxmt", "dxvk", "wined3d", "dllpath-prepend", "msync"],
  "components": { "dxmt": "lib/barrica/dxmt", "dxvk": "lib/barrica/dxvk" },
  "minimumMacOS": "$MACOSX_DEPLOYMENT_TARGET"
}
EOF

    # Las dylibs modificadas pierden su firma; en Apple Silicon basta con una firma ad-hoc.
    find "$ENGINE_DIR/lib" -maxdepth 1 -name '*.dylib' -exec codesign --force -s - {} \; 2>/dev/null
    echo "   motor listo: $ENGINE_DIR ($wine_version)"
}

step_package() {
    log "Creando $OUT/$ENGINE_ID.tar.xz"
    mkdir -p "$OUT"
    tar -C "$STAGE" -cJf "$OUT/$ENGINE_ID.tar.xz" "$ENGINE_ID"
    (cd "$OUT" && shasum -a 256 "$ENGINE_ID.tar.xz" > "$ENGINE_ID.tar.xz.sha256")
    cat "$OUT/$ENGINE_ID.tar.xz.sha256"
    du -h "$OUT/$ENGINE_ID.tar.xz"
}

steps=("$@")
[ ${#steps[@]} -eq 0 ] && steps=(fetch tools deps wine bundle package)
mkdir -p "$BUILD_ROOT/logs"
for s in "${steps[@]}"; do
    case "$s" in
        fetch|tools|deps|wine|bundle|package) "step_$s" ;;
        *) die "paso desconocido: $s" ;;
    esac
done
log "Hecho"
