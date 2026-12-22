#!/usr/bin/env bash
# Comprueba que las librerías nativas de arm64-v8a y x86_64 de un .apk o .aab están alineadas a
# 16 KB (requisito de Google Play para apps que apuntan a Android 15+). Uso:
#   tool/verificar_16kb.sh build/app/outputs/bundle/release/app-release.aab
# Necesita `unzip` y `llvm-readelf` (NDK) o `readelf` (binutils). Sale con 1 si algo no cumple.
set -euo pipefail

archivo="${1:?Uso: $0 archivo.aab|archivo.apk}"
[ -f "$archivo" ] || { echo "No existe $archivo" >&2; exit 2; }

lector=""
if command -v llvm-readelf >/dev/null 2>&1; then
  lector="llvm-readelf"
elif command -v readelf >/dev/null 2>&1; then
  lector="readelf"
else
  for base in "${ANDROID_NDK_HOME:-}" "${ANDROID_NDK_ROOT:-}" "${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk"/*; do
    for host in darwin-x86_64 linux-x86_64; do
      c="$base/toolchains/llvm/prebuilt/$host/bin/llvm-readelf"
      [ -x "$c" ] && lector="$c" && break 2
    done
  done
fi
[ -n "$lector" ] || { echo "No se encontró llvm-readelf ni readelf" >&2; exit 2; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$archivo" '*.so' -d "$tmp" || true

fallos=0
total=0
while IFS= read -r so; do
  case "$so" in */arm64-v8a/*|*/x86_64/*) ;; *) continue ;; esac
  total=$((total + 1))
  # Alineación mínima de los segmentos LOAD (la última columna de `LOAD`).
  minimo=$("$lector" -lW "$so" | awk '$1=="LOAD" {print $NF}' | while read -r a; do printf '%d\n' "$a"; done | sort -n | head -1)
  nombre="${so#"$tmp"/}"
  if [ "${minimo:-0}" -ge 16384 ]; then
    echo "ALINEADA   ($minimo) $nombre"
  else
    echo "SIN ALINEAR ($minimo) $nombre"
    fallos=$((fallos + 1))
  fi
done < <(find "$tmp" -name '*.so' | sort)

echo "Librerías 64 bits revisadas: $total; sin alinear a 16 KB: $fallos"
[ "$total" -gt 0 ] || { echo "No se encontró ninguna librería nativa de 64 bits" >&2; exit 1; }
[ "$fallos" -eq 0 ]
