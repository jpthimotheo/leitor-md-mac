#!/bin/zsh
# Publica uma versão nova: ./publicar.sh 2.1.0 "O que mudou nesta versão"
# Build de teste (pré-lançamento, sem aviso de atualização): ./publicar.sh 2.1.0-beta.1 "notas"
#
# Como funciona:
#   1. Atualiza o número da versão e compila o app do Mac AQUI (universal: chip Apple e Intel).
#   2. Faz o commit, cria a tag e envia ao GitHub. O GitHub Actions cria a Release como rascunho
#      e compila o Windows.
#   3. Espera o Windows terminar, sobe os arquivos do Mac e junta tudo no latest.json.
#   4. Tira a Release do rascunho. Só aí os apps instalados enxergam a versão nova.
#
# Precisa: Rust com os alvos aarch64/x86_64-apple-darwin, Tauri CLI, gh logado na conta dona do
# repositório e a chave das atualizações em ~/.tauri/leitor-markdown.key.
set -euo pipefail
cd "$(dirname "$0")"

REPO="jpthimotheo/leitor-md-mac"
CHAVE="$HOME/.tauri/leitor-markdown.key"
G() { env -u GH_TOKEN -u GITHUB_TOKEN gh "$@"; }

VERSAO="${1:-}"
NOTAS="${2:-}"
if [[ ! "$VERSAO" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
  echo "Uso: ./publicar.sh 2.1.0 \"O que mudou nesta versão\""
  exit 1
fi
TAG="v$VERSAO"
if git rev-parse "$TAG" >/dev/null 2>&1; then
  echo "A versão $TAG já existe."
  exit 1
fi
[[ -f "$CHAVE" ]] || { echo "Chave das atualizações não encontrada em $CHAVE"; exit 1; }
[[ -z "$NOTAS" ]] && NOTAS="Leitor Markdown $VERSAO"

echo "==> 1/4 Versão $VERSAO e compilação do Mac"
python3 - "$VERSAO" <<'EOF'
import json, re, sys
v = sys.argv[1]
p = "src-tauri/tauri.conf.json"
c = json.load(open(p, encoding="utf-8"))
c["version"] = v
open(p, "w", encoding="utf-8").write(json.dumps(c, indent=2, ensure_ascii=False) + "\n")
p = "src-tauri/Cargo.toml"
s = open(p, encoding="utf-8").read()
s = re.sub(r'(?m)^version = ".*"$', f'version = "{v}"', s, count=1)
open(p, "w", encoding="utf-8").write(s)
EOF
(cd src-tauri && cargo update -p leitor-markdown --offline >/dev/null 2>&1 || true)

(cd src-tauri && TAURI_SIGNING_PRIVATE_KEY="$(cat "$CHAVE")" TAURI_SIGNING_PRIVATE_KEY_PASSWORD="" \
  cargo tauri build --target universal-apple-darwin)

B="src-tauri/target/universal-apple-darwin/release/bundle"
APP="$B/macos/Leitor Markdown.app"
codesign --verify --deep --strict "$APP"

SAIDA="build/release-$VERSAO"
rm -rf "$SAIDA"; mkdir -p "$SAIDA"
DMG="Leitor.Markdown_${VERSAO}_universal.dmg"
TGZ="Leitor.Markdown_${VERSAO}_universal.app.tar.gz"
cp "$B/dmg/Leitor Markdown_${VERSAO}_universal.dmg" "$SAIDA/$DMG"
cp "$B/macos/Leitor Markdown.app.tar.gz" "$SAIDA/$TGZ"
cp "$B/macos/Leitor Markdown.app.tar.gz.sig" "$SAIDA/$TGZ.sig"
# Quem ainda usa a versão 1.x (Swift) se atualiza por um .zip com o .app dentro.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$SAIDA/Leitor-Markdown-mac.zip"

echo "==> 2/4 Commit, tag e envio ao GitHub"
git add -A
git commit -m "Versão $VERSAO" || true
git tag -a "$TAG" -m "$NOTAS"
git push origin HEAD
git push origin "$TAG"

echo "==> 3/4 Esperando o GitHub compilar o Windows"
RUN=""
for _ in {1..40}; do
  RUN="$(G run list -R "$REPO" -w "Publicar versão" -b "$TAG" -L 1 --json databaseId -q '.[0].databaseId' 2>/dev/null || true)"
  [[ -n "$RUN" ]] && break
  sleep 15
done
[[ -n "$RUN" ]] || { echo "Não achei a execução do workflow para $TAG."; exit 1; }
echo "Execução: https://github.com/$REPO/actions/runs/$RUN"
G run watch "$RUN" -R "$REPO" --exit-status --interval 30 >/dev/null

echo "==> 4/4 Arquivos do Mac na Release e publicação"
G release download "$TAG" -R "$REPO" -p latest.json -D "$SAIDA" --clobber
python3 - "$SAIDA" "$REPO" "$TAG" "$TGZ" <<'EOF'
import json, sys
saida, repo, tag, tgz = sys.argv[1:]
p = f"{saida}/latest.json"
j = json.load(open(p))
sig = open(f"{saida}/{tgz}.sig").read().strip()
url = f"https://github.com/{repo}/releases/download/{tag}/{tgz}"
for k in ("darwin-aarch64", "darwin-x86_64", "darwin-aarch64-app", "darwin-x86_64-app"):
    j["platforms"][k] = {"signature": sig, "url": url}
json.dump(j, open(p, "w"), indent=2)
EOF
G release upload "$TAG" -R "$REPO" --clobber \
  "$SAIDA/$DMG" "$SAIDA/$TGZ" "$SAIDA/$TGZ.sig" "$SAIDA/Leitor-Markdown-mac.zip" "$SAIDA/latest.json"

if [[ "$VERSAO" == *-* ]]; then
  G release edit "$TAG" -R "$REPO" --draft=false --prerelease
else
  G release edit "$TAG" -R "$REPO" --draft=false --latest
fi

echo ""
echo "Versão $VERSAO publicada: https://github.com/$REPO/releases/tag/$TAG"
