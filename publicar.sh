#!/bin/zsh
# Publica uma versão nova: ./publicar.sh 1.2 "O que mudou nesta versão"
# Atualiza o número no Info.plist, faz commit, cria a tag e envia ao GitHub.
# O GitHub Actions compila e cria a Release; os apps instalados avisam da atualização.
set -euo pipefail
cd "$(dirname "$0")"

VERSAO="${1:-}"
NOTAS="${2:-}"
if [[ ! "$VERSAO" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
  echo "Uso: ./publicar.sh 1.2 \"O que mudou nesta versão\""
  exit 1
fi
if git rev-parse "v$VERSAO" >/dev/null 2>&1; then
  echo "A versão v$VERSAO já existe."
  exit 1
fi
[[ -z "$NOTAS" ]] && NOTAS="Leitor Markdown $VERSAO"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSAO" Info.plist
git add -A
git commit -m "Versão $VERSAO" || true
git tag -a "v$VERSAO" -m "$NOTAS"
git push origin HEAD
git push origin "v$VERSAO"

echo ""
echo "Versão $VERSAO enviada. Acompanhe a publicação em:"
echo "https://github.com/jpthimotheo/leitor-md-mac/actions"
