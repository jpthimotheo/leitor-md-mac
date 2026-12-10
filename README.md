# Leitor Markdown

Aplicativo nativo para macOS que abre e lê arquivos Markdown (`.md`), com um visual inspirado no painel de arquivos do Claude.

É leve (cerca de 150 KB), escrito em Swift com AppKit e WebKit, e não depende de nenhuma biblioteca externa nem de internet.

## Recursos

- **Sumário na lateral**: um tracinho para cada título do documento, com a seção atual destacada em azul. Ao passar o mouse aparece a lista de títulos, e clicar leva até a seção.
- **Prévia e código-fonte**: alterne entre o texto formatado e o Markdown puro (com número de linha) pelos botões no canto superior direito, ou com `Cmd+1` e `Cmd+2`.
- **Copiar o arquivo**: o botão de dois quadrados copia o Markdown inteiro (`Shift+Cmd+C`).
- **Caminho no topo**: mostra `pasta / subpasta / arquivo.md`. Clicar numa pasta abre ela no Finder.
- **Busca no texto**: procura enquanto você digita, marca todas as ocorrências e mostra "2 de 5". `Enter` ou `Cmd+G` vai para a próxima, `Shift+Enter` ou `Shift+Cmd+G` volta.
- **Blocos de código** com cores por linguagem (Python, JavaScript, Swift, SQL, JSON, HTML, shell e outras) e botão "Copiar".
- **Atualização automática**: se o arquivo for alterado em outro programa, o documento é recarregado sem perder o ponto da leitura.
- **Tema claro e escuro**, seguindo a configuração do Mac.
- Zoom (`Cmd +`, `Cmd -`, `Cmd 0`), impressão e PDF (`Cmd+P`), abas e várias janelas.
- Links da web abrem no navegador; links para outros `.md` abrem no próprio app.

### Markdown suportado

Títulos (`#` e sublinhados), negrito, itálico, tachado, `==marcado==`, código inline e em bloco, citações, listas aninhadas, listas numeradas, listas de tarefas (`- [x]`), tabelas com alinhamento, linhas horizontais, links, imagens (inclusive com caminho relativo), URLs soltas, HTML embutido e front matter YAML.

## Requisitos

- Mac com chip Apple (M1 ou mais novo)
- macOS 13 (Ventura) ou mais recente

## Instalação

1. Baixe o `Leitor Markdown.zip` da [última versão](https://github.com/jpthimotheo/leitor-md-mac/releases/latest) e descompacte.
2. Arraste o `Leitor Markdown.app` para a pasta **Aplicativos**.
3. Na primeira vez, o macOS vai avisar que não pôde verificar o app, porque ele não é assinado com uma conta de desenvolvedor da Apple. Para liberar:
   - tente abrir o app uma vez e clique em "Concluído" no aviso;
   - vá em **Ajustes do Sistema > Privacidade e Segurança**, role até o fim e clique em **"Abrir Mesmo Assim"**;
   - confirme com a senha do Mac.

   Isso só é preciso na primeira abertura.

Se o macOS disser que o app "está danificado", rode no Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Leitor Markdown.app"
```

## Atualizações

O app se atualiza sozinho. Ao abrir, ele consulta a última versão publicada neste repositório e, se houver uma mais nova, mostra as novidades com as opções **Atualizar Agora**, **Depois** ou **Pular Esta Versão**. Ao atualizar, ele baixa a versão nova, confere o pacote, troca o app e reabre com os mesmos arquivos.

No menu **Leitor Markdown** ficam as opções **Procurar Atualizações…** e **Procurar Atualizações Automaticamente** (para desligar a consulta ao abrir).

A atualização automática existe a partir da versão 1.1. Quem tem a 1.0 precisa baixar a versão nova uma vez, manualmente.

### Deixar como padrão para arquivos .md

No Finder, clique com o botão direito em qualquer arquivo `.md` > **Obter Informações** > em "Abrir com", escolha **Leitor Markdown** > **Alterar Tudo…**.

## Como compilar

É preciso ter o Xcode, ou as Command Line Tools, instalado.

```bash
./build.sh
```

O script gera o ícone, compila, assina localmente (assinatura ad-hoc) e instala em `~/Applications/Leitor Markdown.app`. Para só gerar o app em `build/`, sem instalar:

```bash
./build.sh --sem-instalar
```

Para gerar o `.zip` de distribuição:

```bash
ditto -c -k --sequesterRsrc --keepParent "build/Leitor Markdown.app" "Leitor Markdown.zip"
```

## Publicar uma versão nova

Com as mudanças prontas, rode:

```bash
./publicar.sh 1.2 "O que mudou nesta versão"
```

O script atualiza o número da versão, faz o commit, cria a tag `v1.2` e envia ao GitHub. O GitHub Actions ([release.yml](.github/workflows/release.yml)) compila o app num Mac da nuvem e publica a Release com o `.zip`. O texto entre aspas aparece como "Novidades" no aviso de atualização dos usuários.

O andamento fica na aba [Actions](https://github.com/jpthimotheo/leitor-md-mac/actions). Leva poucos minutos.

## Estrutura

| Arquivo | O que faz |
|---|---|
| `Sources/main.swift` | Janela, barra de ferramentas, menus, busca, abertura de arquivos e links |
| `Sources/Markdown.swift` | Conversor de Markdown para HTML, feito do zero |
| `Sources/Updater.swift` | Procura versões novas no GitHub e instala a atualização |
| `Sources/Style.swift` | Visual (CSS), sumário lateral, cores do código, botão Copiar e busca |
| `Tools/GerarIcone.swift` | Desenha o ícone do app |
| `Info.plist` | Nome do app e associação com arquivos `.md` |
| `build.sh` | Compila e instala |
| `publicar.sh` | Publica uma versão nova (commit, tag e envio) |
| `.github/workflows/release.yml` | Compila e cria a Release quando chega uma tag `v*` |

## Privacidade e segurança

- O app só **lê** os arquivos: não tem opção de salvar e nunca altera o que abre.
- A única conexão com a internet é a consulta de atualizações à API pública do GitHub (`api.github.com`) e o download da versão nova. Nenhum dado seu ou dos seus arquivos é enviado. Dá para desligar em **Procurar Atualizações Automaticamente**.
- O JavaScript que estiver dentro de um arquivo Markdown **não é executado**. Os recursos interativos (sumário, busca, botão Copiar) rodam num ambiente separado do WebKit, isolado do conteúdo do arquivo.

## Limitações

- Funciona só em Macs com chip Apple. Para Mac Intel, seria preciso compilar uma versão universal.
- Não tem fórmulas matemáticas (LaTeX) nem diagramas (Mermaid).
- As fontes do Claude são proprietárias, então o app usa as fontes do próprio macOS. O visual é parecido, mas não idêntico.

## Licença

Distribuído sob a licença MIT. Veja o arquivo [LICENSE](LICENSE).

Este projeto não tem relação com a Anthropic. O nome Claude aparece apenas como referência ao visual que serviu de inspiração.
