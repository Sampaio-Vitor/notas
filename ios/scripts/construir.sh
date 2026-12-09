#!/bin/sh
# Gera o projeto e compila para o simulador. Vários agentes podem rodar ao mesmo tempo:
# o xcodegen roda um por vez e cada um tem a sua pasta de build.
# uso: scripts/construir.sh <nome> "<simulador>"   (ex.: scripts/construir.sh notas "iPhone Air")
cd "$(dirname "$0")/.." || exit 1
NOME=${1:-dd}; SIM=${2:-iPhone 17 Pro}
until mkdir /tmp/prumo-xcodegen.lock 2>/dev/null; do sleep 1; done
xcodegen generate --quiet; rmdir /tmp/prumo-xcodegen.lock
xcodebuild -project Prumo.xcodeproj -scheme Prumo -destination "platform=iOS Simulator,name=$SIM" \
  -derivedDataPath "build/dd-$NOME" build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)" | sort -u
echo "app: build/dd-$NOME/Build/Products/Debug-iphonesimulator/Prumo.app"
