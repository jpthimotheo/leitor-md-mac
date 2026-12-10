#!/bin/zsh
# Publica uma versão nova: ./publicar.sh 2.1.0 "O que mudou nesta versão"
# Build de teste (pré-lançamento, sem aviso de atualização): ./publicar.sh 2.1.0-beta.1 "notas"
# Atualiza o número da versão, faz commit, cria a tag e envia ao GitHub.
# O GitHub Actions compila para Mac e Windows e cria a Release; os apps instalados avisam da atualização.
set -euo pipefail
cd "$(dirname "$0")"

VERSAO="${1:-}"
NOTAS="${2:-}"
if [[ ! "$VERSAO" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
  echo "Uso: ./publicar.sh 2.1.0 \"O que mudou nesta versão\""
  exit 1
fi
if git rev-parse "v$VERSAO" >/dev/null 2>&1; then
  echo "A versão v$VERSAO já existe."
  exit 1
fi
[[ -z "$NOTAS" ]] && NOTAS="Leitor Markdown $VERSAO"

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

git add -A
git commit -m "Versão $VERSAO" || true
git tag -a "v$VERSAO" -m "$NOTAS"
git push origin HEAD
git push origin "v$VERSAO"

echo ""
echo "Versão $VERSAO enviada. Acompanhe a publicação em:"
echo "https://github.com/jpthimotheo/leitor-md-mac/actions"
