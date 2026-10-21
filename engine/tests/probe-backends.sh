#!/bin/bash
# Comprueba qué DLL de Direct3D carga cada capa gráfica en una botella.
#
# Uso: engine/tests/probe-backends.sh <botella> [capa ...]
#   capas: wined3d dxmt dxvk d3dmetal (por defecto, las tres primeras)
#
# Compila d3dprobe con el llvm-mingw del build del motor, lo ejecuta con cada capa y lista
# los archivos de Direct3D que el proceso tiene mapeados (lsof) mientras corre.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BOTTLE="${1:?uso: probe-backends.sh <botella> [capa ...]}"; shift
BACKENDS=("$@"); [ ${#BACKENDS[@]} -eq 0 ] && BACKENDS=(wined3d dxmt dxvk)
BUILD_ROOT="${BARRICA_BUILD_DIR:-$HOME/Library/Developer/Barrica/engine-build}"
CLI="${BARRICA_CLI:-$ROOT/.build/debug/barrica}"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

MINGW="$(echo "$BUILD_ROOT"/src/llvm-mingw/llvm-mingw-*/bin)"
"$MINGW/x86_64-w64-mingw32-clang" -O2 "$HERE/d3dprobe.c" -o "$OUT/d3dprobe64.exe" -ld3d11 -ldxgi -ldxguid
"$MINGW/i686-w64-mingw32-clang" -O2 "$HERE/d3dprobe.c" -o "$OUT/d3dprobe32.exe" -ld3d11 -ldxgi -ldxguid

"$CLI" bottle set "$BOTTLE" --env D3DPROBE_WAIT=1 > /dev/null
for backend in "${BACKENDS[@]}"; do
    for bits in 64 32; do
        echo "=== $backend · $bits bits"
        "$CLI" run "$BOTTLE" "$OUT/d3dprobe$bits.exe" --graphics "$backend" --quiet > "$OUT/run.txt" 2>&1 &
        cli=$!
        pid=""
        for _ in $(seq 1 60); do
            pid="$(pgrep -f "d3dprobe$bits.exe" | grep -v "^$cli$" | tail -1 || true)"
            [ -n "$pid" ] && lsof -p "$pid" 2>/dev/null | grep -qiE "d3d11|dxgi" && break
            sleep 0.5
        done
        if [ -n "$pid" ]; then
            lsof -p "$pid" 2>/dev/null | awk '{print $NF}' \
                | grep -iE "d3d1[0-2]|dxgi|winemetal|D3DMetal|libd3dshared|MoltenVK|wined3d" \
                | sed "s|$HOME|~|" | sort -u | sed 's/^/   /'
        fi
        wait "$cli" || true
        log="$(grep '^Log: ' "$OUT/run.txt" | cut -c6-)"
        grep -E "^Capa|^Aviso" "$OUT/run.txt" | sed 's/^/   /'
        [ -n "$log" ] && grep -E "d3dprobe|D3D1[12]|adaptador|d3d12" "$log" | sed 's/^/   /'
    done
done
"$CLI" bottle set "$BOTTLE" --env D3DPROBE_WAIT= > /dev/null
