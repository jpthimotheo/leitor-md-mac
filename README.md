<p align="center">
  <img src="docs/logo.png" width="128" alt="Logo do Leitor Markdown">
</p>

<h1 align="center">Leitor Markdown</h1>

<p align="center">
  Aplicativo para <b>Mac e Windows</b> que abre e lê arquivos Markdown (<code>.md</code>), com um visual inspirado no painel de arquivos do Claude.
</p>

<p align="center">
  <a href="https://github.com/jpthimotheo/leitor-md-mac/releases/latest"><b>Baixar a última versão</b></a>
</p>

<p align="center">
  <img src="docs/previa-escuro.png" alt="Documento aberto no Leitor Markdown, tema escuro">
</p>

Feito em Rust com [Tauri](https://tauri.app): a janela usa o navegador que já vem no sistema (WebKit no Mac, Edge WebView2 no Windows), então o app é pequeno (cerca de 6 MB para baixar) e abre rápido.

## Recursos

- **Salvar como PDF**: gera o PDF direto, já paginado em A4, sem passar pela janela de impressão (`Ctrl+Shift+S` / `Cmd+Shift+S`).
- **Sumário na lateral**: um tracinho para cada título, com a seção atual destacada em azul. Ao passar o mouse aparece a lista de títulos, e clicar leva até a seção.
- **Prévia e código-fonte**: alterne entre o texto formatado e o Markdown puro, com número de linha (`Ctrl+1` e `Ctrl+2`).
- **Copiar o arquivo**: copia o Markdown inteiro (`Ctrl+Shift+C`).
- **Caminho no topo**: mostra `pasta / subpasta / arquivo.md`. Clicar numa pasta abre ela no Finder ou no Explorador de Arquivos.
- **Busca no texto**: procura enquanto você digita, marca todas as ocorrências e mostra "2 de 5". `Enter` vai para a próxima, `Shift+Enter` volta.
- **Blocos de código** com cores por linguagem e botão "Copiar".
- **Atualização automática do documento**: se o arquivo for alterado em outro programa, ele recarrega sozinho.
- **Arraste e solte**: arraste um `.md` para a janela para abrir.
- Tema claro e escuro, zoom (`Ctrl +`, `Ctrl -`, `Ctrl 0`), impressão, várias janelas.

No Mac, os atalhos usam `Cmd` no lugar de `Ctrl`.

### Telas

| Sumário na lateral | Busca no texto |
|---|---|
| ![Lista de títulos aberta ao passar o mouse no sumário](docs/sumario-claro.png) | ![Busca marcando as ocorrências de "serra", com contador 2 de 3](docs/busca-claro.png) |

| Código-fonte com número de linha |
|---|
| ![Markdown puro com cores e número de linha, tema escuro](docs/codigo-fonte-escuro.png) |

### Markdown suportado

Títulos, negrito, itálico, tachado, código inline e em bloco, citações, listas aninhadas e numeradas, listas de tarefas (`- [x]`), tabelas com alinhamento, notas de rodapé, linhas horizontais, links, imagens (inclusive com caminho relativo), URLs soltas, HTML básico e front matter YAML.

## Instalação

Baixe a [última versão](https://github.com/jpthimotheo/leitor-md-mac/releases/latest).

### Mac

1. Baixe o arquivo `Leitor.Markdown_..._universal.dmg` e abra.
2. Na janela que aparece, **arraste o Leitor Markdown para a pasta Aplicativos**.
3. Abra o app pela pasta Aplicativos. Na primeira vez, o macOS avisa que não pôde verificar o app, porque ele não é assinado com uma conta de desenvolvedor da Apple. Para liberar:
   - clique em "Concluído" no aviso;
   - vá em **Ajustes do Sistema > Privacidade e Segurança**, role até o fim e clique em **"Abrir Mesmo Assim"**.

   Isso só é preciso na primeira abertura. Funciona em Mac com chip Apple e com processador Intel (macOS 11 ou mais recente).

### Windows

1. Baixe o arquivo `Leitor.Markdown_..._x64-setup.exe` e execute.
2. Se aparecer "O Windows protegeu o computador", clique em **Mais informações > Executar assim mesmo**. O aviso aparece porque o instalador não tem certificado pago da Microsoft.
3. Siga o instalador. Ele não pede senha de administrador.

Funciona no Windows 10 e 11.

### Deixar como padrão para arquivos .md

- **Mac**: botão direito num `.md` > **Obter Informações** > em "Abrir com", escolha **Leitor Markdown** > **Alterar Tudo…**.
- **Windows**: botão direito num `.md` > **Abrir com** > **Escolher outro aplicativo** > **Leitor Markdown** > marque "Sempre usar este aplicativo".

## Atualizações

O app se atualiza sozinho. Ao abrir, ele consulta a última versão publicada neste repositório e, se houver uma mais nova, mostra as novidades com as opções **Atualizar Agora**, **Depois** ou **Pular Esta Versão**. As atualizações são assinadas digitalmente: o app só instala uma versão nova se a assinatura bater com a chave pública que vem dentro dele.

Também dá para procurar manualmente em **Ajuda > Procurar Atualizações…**.

**Vindo da versão 1.x (Swift, só Mac)?** Ela também se atualiza sozinha para a 2.0: a Release inclui um `.zip` no formato que a 1.x entende.

## Converter para PDF pela linha de comando

```bash
"/Applications/Leitor Markdown.app/Contents/MacOS/leitor-markdown" --pdf saida.pdf entrada.md
```

No Windows, use o `leitor-markdown.exe` da pasta de instalação com os mesmos argumentos.

## Como compilar

Requisitos: [Rust](https://rustup.rs) e o Tauri CLI (`cargo install tauri-cli --version "^2"`). No Mac, as Command Line Tools do Xcode; no Windows, o Visual Studio Build Tools com "Desenvolvimento para desktop com C++".

```bash
cd src-tauri
cargo tauri dev                 # abre o app em modo de desenvolvimento
cargo test --lib                # testes do conversor de Markdown
cargo tauri build --bundles app,dmg --config '{"bundle":{"createUpdaterArtifacts":false}}'
```

No Mac, para gerar o app universal (chip Apple e Intel), instale os dois alvos (`rustup target add aarch64-apple-darwin x86_64-apple-darwin`) e use `--target universal-apple-darwin`.

## Publicar uma versão nova

```bash
./publicar.sh 2.1.0 "O que mudou nesta versão"
```

Rode **num Mac**. O script:

1. atualiza o número da versão e **compila o app do Mac na sua máquina** (universal: chip Apple e Intel);
2. faz o commit, cria a tag `v2.1.0` e envia ao GitHub. O workflow [Publicar versão](.github/workflows/release.yml) cria a Release como rascunho e **compila o Windows no GitHub Actions**;
3. espera o Windows terminar, sobe os arquivos do Mac e junta os dois no `latest.json`;
4. tira a Release do rascunho. Só nesse momento os apps instalados enxergam a versão nova.

O Mac é compilado localmente porque a fila de computadores Mac do GitHub costuma ser longa e às vezes desiste sem compilar. Precisa da chave das atualizações em `~/.tauri/leitor-markdown.key` e do `gh` logado na conta dona do repositório.

A Release fica com:

| Arquivo | Para quê |
|---|---|
| `*_universal.dmg` | Instalação no Mac |
| `*_x64-setup.exe` | Instalação no Windows |
| `*.app.tar.gz`, `*.sig`, `latest.json` | Atualização automática |
| `Leitor-Markdown-mac.zip` | Atualização de quem ainda está na 1.x |

O texto entre aspas aparece como "Novidades" no aviso de atualização.

**Build de teste:** use um número com hífen, por exemplo `./publicar.sh 2.1.0-beta.1 "notas"`. A Release sai marcada como pré-lançamento: os instaladores ficam disponíveis para baixar, mas ela não conta como "última versão", então nenhum app instalado recebe aviso de atualização. Quando a versão final (`2.1.0`) sair, quem instalou o beta recebe a atualização normalmente.

Em pull requests (ou quando disparado à mão em **Actions > Verificar > Run workflow**), o workflow [Verificar](.github/workflows/verificar.yml) roda os testes e compila nos dois sistemas, sem publicar nada. O instalador fica em **Actions > (execução) > Artifacts** por 14 dias, para testar antes de lançar.

### Chave das atualizações

As atualizações são assinadas com uma chave privada que fica **fora do repositório** (no Mac de quem publica, em `~/.tauri/leitor-markdown.key`) e nos *secrets* do GitHub `TAURI_SIGNING_PRIVATE_KEY` e `TAURI_SIGNING_PRIVATE_KEY_PASSWORD`. Se essa chave for perdida, os apps já instalados não aceitam mais atualizações e precisam ser reinstalados manualmente. Guarde uma cópia em lugar seguro.

## Estrutura

| Caminho | O que faz |
|---|---|
| `src-tauri/src/lib.rs` | Janelas, menus, abrir arquivos e links, observar mudanças, atualizações |
| `src-tauri/src/markdown.rs` | Markdown para HTML e limpeza do HTML (com testes) |
| `src-tauri/src/pdf.rs` | Salvar como PDF no Mac e no Windows |
| `src-tauri/tauri.conf.json` | Nome, ícones, associação com `.md`, DMG, instalador, atualizador |
| `ui/` | Tela: `index.html`, `app.css`, `app.js` (sumário, busca, cores no código) |
| `tools/` | Geradores do ícone e do fundo do DMG (Swift, só Mac) |
| `docs/` | Logo e prints usados neste README |
| `publicar.sh` | Publica uma versão nova |
| `CHANGELOG.md` | Novidades de cada versão |

## Privacidade e segurança

- O app só **lê** os arquivos: não tem opção de salvar o Markdown e nunca altera o que abre.
- O HTML gerado a partir do Markdown passa por uma limpeza que remove scripts e atributos perigosos, e a janela tem uma política de segurança (CSP) que bloqueia scripts que não sejam do próprio app. Um `.md` malicioso não consegue rodar código.
- A única conexão com a internet é a consulta de atualizações ao GitHub e o download da versão nova. Nenhum dado seu ou dos seus arquivos é enviado. Imagens da internet citadas no documento também são carregadas.

## Licença

Distribuído sob a licença MIT. Veja o arquivo [LICENSE](LICENSE).

Este projeto não tem relação com a Anthropic. O nome Claude aparece apenas como referência ao visual que serviu de inspiração.
