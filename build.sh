#!/bin/zsh
# Compila o Leitor Markdown e instala em ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Leitor Markdown.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/tmp

echo "Gerando ícone..."
swiftc -O Tools/GerarIcone.swift -o build/tmp/gerar-icone
build/tmp/gerar-icone build/tmp/AppIcon.iconset
iconutil -c icns build/tmp/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

echo "Compilando..."
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  Sources/Markdown.swift Sources/Style.swift Sources/Updater.swift Sources/main.swift \
  -framework AppKit -framework WebKit \
  -o "$APP/Contents/MacOS/LeitorMarkdown"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

if [[ "${1:-}" != "--sem-instalar" ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/"Leitor Markdown.app"
  cp -R "$APP" ~/Applications/
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f ~/Applications/"Leitor Markdown.app"
  echo "Instalado em ~/Applications/Leitor Markdown.app"
fi
