import AppKit
import WebKit

// Visual inspirado no painel de arquivos do Claude: fundo neutro, texto sem serifa,
// sumário lateral, caminho da pasta no topo, blocos de código com cores e botão "Copiar".
// Usa só fontes do sistema (as fontes do Claude são proprietárias).

enum Style {
    static let fundoClaro = NSColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let fundoEscuro = NSColor(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1B / 255, alpha: 1)

    static var fundoJanela: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? fundoEscuro : fundoClaro
        }
    }

    static let css = """
    :root {
      color-scheme: light dark;
      --fundo: #FFFFFF; --texto: #1F1F1F; --texto2: #444444; --texto3: #8A8A8A;
      --borda: rgba(0, 0, 0, 0.1); --borda-forte: rgba(0, 0, 0, 0.22);
      --argila: #D97757; --argila-escura: #C6613F; --azul: #2F6FDB; --barra: #C9C9C9;
      --codigo-fundo: #F5F5F4; --codigo-inline-fundo: rgba(31, 30, 29, 0.06); --codigo-inline: #B5403A;
      --tok-palavra: #A626A4; --tok-texto: #50A14F; --tok-comentario: #9A9A93; --tok-numero: #986801;
      --tok-funcao: #4078F2; --tok-tipo: #B07A00; --tok-tag: #E45649; --tok-attr: #986801;
      --marca: rgba(217, 119, 87, 0.25);
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --fundo: #1B1B1B; --texto: #ECECEC; --texto2: #C4C4C4; --texto3: #8E8E8E;
        --borda: rgba(255, 255, 255, 0.1); --borda-forte: rgba(255, 255, 255, 0.22);
        --argila: #D97757; --argila-escura: #E58A6C; --azul: #7AA7F0; --barra: #6A6A6A;
        --codigo-fundo: #242424; --codigo-inline-fundo: rgba(222, 220, 209, 0.08); --codigo-inline: #F08A80;
        --tok-palavra: #C678DD; --tok-texto: #98C379; --tok-comentario: #7F848E; --tok-numero: #D19A66;
        --tok-funcao: #61AFEF; --tok-tipo: #E5C07B; --tok-tag: #E06C75; --tok-attr: #D19A66;
        --marca: rgba(217, 119, 87, 0.35);
      }
    }
    html { background: var(--fundo); }
    body {
      margin: 0; padding: 0 0 80px; background: var(--fundo); color: var(--texto);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Arial, sans-serif;
      font-size: 16px; line-height: 1.65;
      -webkit-font-smoothing: antialiased; text-rendering: optimizeLegibility;
    }
    ::selection { background: var(--marca); }
    .markdown { max-width: 760px; margin: 0 auto; padding: 36px 40px 0 96px; overflow-wrap: break-word; }

    /* Caminho da pasta no topo */
    .breadcrumb {
      position: sticky; top: 0; z-index: 5; background: var(--fundo);
      border-bottom: 1px solid var(--borda); padding: 12px 22px;
      font-size: 14px; color: var(--texto3); white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .breadcrumb a { color: inherit; text-decoration: none; }
    .breadcrumb a:hover { color: var(--texto); text-decoration: underline; }
    .breadcrumb .sep { margin: 0 6px; opacity: .8; }
    .breadcrumb .atual { color: var(--texto); }

    /* Sumário lateral */
    .outline {
      position: fixed; top: 92px; left: 34px; z-index: 6; padding: 6px 6px 6px 0;
      max-height: calc(100vh - 130px);
    }
    .outline .bars { display: flex; flex-direction: column; gap: 9px; padding: 4px 0; cursor: pointer; }
    .outline .bar { height: 3px; border-radius: 2px; background: var(--barra); transition: background .15s; }
    .outline .bar.l1 { width: 36px; } .outline .bar.l2 { width: 30px; }
    .outline .bar.l3 { width: 24px; } .outline .bar.l4 { width: 18px; }
    .outline .bar.ativo { background: var(--azul); width: 44px; }
    .outline .lista {
      display: none; position: absolute; top: -8px; left: -10px; min-width: 240px; max-width: 340px;
      max-height: calc(100vh - 120px); overflow-y: auto;
      background: var(--fundo); border: 1px solid var(--borda-forte); border-radius: 10px;
      box-shadow: 0 8px 28px rgba(0,0,0,.18); padding: 6px;
      font-size: 13px; line-height: 1.35;
    }
    .outline:hover .lista { display: block; }
    .outline .lista a {
      display: block; padding: 5px 10px; border-radius: 6px; color: var(--texto2); text-decoration: none;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .outline .lista a:hover { background: var(--codigo-inline-fundo); color: var(--texto); }
    .outline .lista a.ativo { color: var(--azul); }
    .outline .lista a.l2 { padding-left: 22px; } .outline .lista a.l3 { padding-left: 34px; }
    .outline .lista a.l4 { padding-left: 46px; }
    @media (max-width: 760px) {
      .outline { display: none; }
      .markdown { padding-left: 32px; padding-right: 32px; }
    }

    /* Busca */
    mark.busca { background: rgba(250, 204, 21, 0.4); color: inherit; border-radius: 2px; padding: 0; }
    mark.busca.atual { background: #F59E0B; color: #111; box-shadow: 0 0 0 1px #F59E0B; }
    .busca-info {
      display: none; position: fixed; top: 54px; right: 18px; z-index: 7;
      font-size: 12px; padding: 4px 10px; border-radius: 6px; color: var(--texto2);
      background: var(--fundo); border: 1px solid var(--borda-forte); box-shadow: 0 2px 8px rgba(0,0,0,.12);
    }
    .busca-info.vazio { color: #DC2626; }

    /* Código-fonte */
    .fonte { padding: 18px 0 0; }
    .fonte table { border-collapse: collapse; width: 100%; font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 13px; line-height: 1.6; }
    .fonte td { border: 0; padding: 0; vertical-align: top; }
    .fonte .ln { width: 1%; padding: 0 18px 0 22px; text-align: right; color: var(--texto3); opacity: .7; user-select: none; -webkit-user-select: none; }
    .fonte .lc { padding-right: 24px; white-space: pre-wrap; word-break: break-word; color: var(--texto); }
    .fonte tr:hover td { background: var(--codigo-inline-fundo); }
    .fonte .s-h { color: var(--azul); font-weight: 600; }
    .fonte .s-f { color: var(--texto3); }
    .fonte .s-c { color: var(--tok-texto); }
    .fonte .s-q { color: var(--texto3); font-style: italic; }
    .fonte .s-l { color: var(--argila); }
    .markdown > :first-child { margin-top: 0 !important; }

    p { margin: 0 0 1em; }
    h1, h2, h3, h4, h5, h6 {
      font-weight: 600; color: var(--texto); line-height: 1.3; position: relative;
      margin: 1.7em 0 0.55em; letter-spacing: -0.01em;
    }
    h1 { font-size: 2.1em; font-weight: 700; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; }
    h4 { font-size: 1em; } h5 { font-size: 0.95em; } h6 { font-size: 0.9em; color: var(--texto2); }
    .anchor {
      position: absolute; left: -1.1em; padding-right: .3em; opacity: 0; transition: opacity .15s;
      color: var(--texto3); text-decoration: none; font-weight: 400;
    }
    h1:hover .anchor, h2:hover .anchor, h3:hover .anchor,
    h4:hover .anchor, h5:hover .anchor, h6:hover .anchor { opacity: 1; }

    a {
      color: inherit; text-decoration: underline; text-underline-offset: 3px;
      text-decoration-color: var(--borda-forte); text-decoration-thickness: 1px; transition: all .15s;
    }
    a:hover { color: var(--argila); text-decoration-color: var(--argila); }
    strong { font-weight: 600; }

    ul, ol { margin: 0 0 1em; padding-left: 1.6em; }
    li { margin: 0.3em 0; padding-left: 0.2em; }
    li::marker { color: var(--texto3); }
    li > ul, li > ol { margin: 0.3em 0 0; }
    li > p { margin: 0 0 0.5em; }
    li.task { list-style: none; }
    li.task > input {
      margin: 0 .45em 0 -1.4em; vertical-align: -1px; accent-color: var(--argila);
    }

    blockquote {
      margin: 0 0 1em; padding: 0.1em 0 0.1em 1.1em; color: var(--texto2);
      border-left: 3px solid var(--borda-forte);
    }
    blockquote > :last-child { margin-bottom: 0; }

    hr { border: 0; height: 1px; background: var(--borda); margin: 2em 0; }
    img { max-width: 100%; border-radius: 8px; }
    mark { background: var(--marca); color: inherit; padding: 0 .15em; border-radius: 3px; }
    del { color: var(--texto3); }
    details { margin: 0 0 1em; } summary { cursor: pointer; font-weight: 600; }

    code, pre, kbd {
      font-family: ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace;
    }
    :not(pre) > code {
      font-size: 0.84em; padding: 0.12em 0.36em; border-radius: 5px;
      background: var(--codigo-inline-fundo); color: var(--codigo-inline);
      border: 0.5px solid var(--borda);
    }
    kbd {
      font-size: 0.8em; padding: 0.1em 0.4em; border-radius: 5px;
      border: 1px solid var(--borda-forte); border-bottom-width: 2px;
    }

    .code-block {
      position: relative; margin: 0 0 1.1em; border-radius: 10px;
      background: var(--codigo-fundo); border: 0.5px solid var(--borda);
    }
    .code-head {
      display: flex; align-items: center; justify-content: space-between;
      padding: 7px 10px 0 14px; height: 26px;
      font: 12px/1 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; color: var(--texto3);
    }
    .code-copy {
      font: inherit; color: var(--texto3); background: transparent; border: 0; cursor: pointer;
      padding: 4px 8px; border-radius: 6px; display: inline-flex; align-items: center; gap: 5px;
    }
    .code-copy:hover { background: var(--codigo-inline-fundo); color: var(--texto); }
    .code-copy svg { width: 13px; height: 13px; }
    pre { margin: 0 0 1.1em; padding: 12px 16px 14px; overflow-x: auto; line-height: 1.55; }
    .code-block pre { margin: 0; background: transparent; }
    pre:not(.code-block pre) { background: var(--codigo-fundo); border-radius: 10px; border: 0.5px solid var(--borda); }
    pre code { font-size: 13.5px; white-space: pre; color: var(--texto); }
    pre.frontmatter code { color: var(--texto3); }

    .t-k { color: var(--tok-palavra); }
    .t-s { color: var(--tok-texto); }
    .t-c { color: var(--tok-comentario); font-style: italic; }
    .t-n { color: var(--tok-numero); }
    .t-f { color: var(--tok-funcao); }
    .t-t { color: var(--tok-tipo); }
    .t-g { color: var(--tok-tag); }
    .t-a { color: var(--tok-attr); }

    .table-wrap { overflow-x: auto; margin: 0 0 1.1em; }
    table {
      border-collapse: collapse; min-width: 50%; max-width: 100%;
      font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; font-size: 0.86em;
      line-height: 1.5;
    }
    th, td { padding: 8px 14px 8px 0; border-bottom: 1px solid var(--borda); vertical-align: top; text-align: left; }
    th { font-weight: 600; border-bottom: 1px solid var(--borda-forte); }
    tr:last-child td { border-bottom: 0; }
    th:last-child, td:last-child { padding-right: 0; }

    @media print {
      body { padding: 0; font-size: 11.5pt; background: #fff; }
      .anchor, .code-copy, .outline, .busca-info { display: none; }
      mark.busca { background: none; box-shadow: none; }
      .breadcrumb { position: static; }
      .markdown { padding: 0; }
      pre, blockquote, table, img, .code-block { page-break-inside: avoid; }
    }
    """

    /// Roda num "mundo" isolado do WebKit: o JavaScript do próprio arquivo continua desligado.
    static let script = #"""
    (function () {
      const KW = new Set(("abstract and as assert async await break case catch class const continue debugger def default defer del " +
        "delete do elif else end enum except export extends extension false final finally fn for foreach from func function " +
        "go guard if impl implements import in include instanceof interface is lambda let loop match mod module mut namespace " +
        "new nil none not null of or override package pass private protected protocol pub public raise readonly require " +
        "rescue return select self static struct super switch then this throw throws trait true try type typeof undefined " +
        "union unless until use using var void when where while with yield True False None echo fi done esac local " +
        "SELECT FROM WHERE AND OR NOT INSERT INTO VALUES UPDATE SET DELETE CREATE TABLE ALTER DROP JOIN LEFT RIGHT INNER " +
        "OUTER ON GROUP BY ORDER HAVING LIMIT OFFSET AS DISTINCT UNION ALL NULL IS IN LIKE BETWEEN CASE WHEN THEN ELSE END " +
        "PRIMARY KEY FOREIGN REFERENCES INDEX DEFAULT ASC DESC COUNT SUM AVG MIN MAX EXISTS").split(" "));
      const HASH = new Set(["python","py","sh","bash","zsh","shell","yaml","yml","ruby","rb","r","toml","ini","conf","dockerfile","makefile","perl","pl","elixir","ex","nim","coffee","properties","env"]);
      const DASH = new Set(["sql","mysql","postgres","postgresql","lua","haskell","hs","ada"]);
      const MARKUP = new Set(["html","xml","svg","vue","xhtml","plist"]);
      const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
      const span = (c, s) => '<span class="t-' + c + '">' + esc(s) + "</span>";

      function highlightMarkup(src) {
        return src.replace(/<!--[\s\S]*?-->|<\/?[\w:-]+(?:\s+[\w:-]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*\s*\/?>|[^<]+|</g, m => {
          if (m.startsWith("<!--")) return span("c", m);
          if (!m.startsWith("<") || m === "<") return esc(m);
          return m.replace(/^(<\/?)([\w:-]+)|([\w:-]+)(\s*=\s*)("[^"]*"|'[^']*'|[^\s>]+)|(\/?>)$|[\s\S]/g, (x, open, tag, attr, eq, val, close) => {
            if (tag) return esc(open) + span("g", tag);
            if (attr) return span("a", attr) + esc(eq) + span("s", val);
            if (close) return esc(close);
            return esc(x);
          });
        });
      }

      function highlight(src, lang) {
        if (MARKUP.has(lang)) return highlightMarkup(src);
        const parts = [];
        if (HASH.has(lang)) parts.push("#[^\\n]*");
        else if (DASH.has(lang)) parts.push("--[^\\n]*", "\\/\\*[\\s\\S]*?\\*\\/");
        else if (lang !== "json" && lang !== "text" && lang !== "txt" && lang !== "plaintext") parts.push("\\/\\/[^\\n]*", "\\/\\*[\\s\\S]*?\\*\\/", "#(?:!|include|define|if|endif|import|pragma)[^\\n]*");
        const comment = parts.length ? "(" + parts.join("|") + ")|" : "()";
        const re = new RegExp(comment +
          "(\"\"\"[\\s\\S]*?\"\"\"|'''[\\s\\S]*?'''|\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|`(?:\\\\.|[^`\\\\])*`)|" +
          "(\\b(?:0x[\\da-fA-F_]+|\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)\\b)|" +
          "([A-Za-z_$][\\w$]*)(?=\\s*\\()|" +
          "(@?[A-Za-z_$][\\w$]*)", "g");
        if (lang === "text" || lang === "txt" || lang === "plaintext") return esc(src);
        let out = "", last = 0, m;
        while ((m = re.exec(src)) !== null) {
          if (m[0] === "") { re.lastIndex++; continue; }
          out += esc(src.slice(last, m.index));
          const [all, c, s, n, f, w] = m;
          if (c) out += span("c", all);
          else if (s) out += (lang === "json" && /^\s*:/.test(src.slice(re.lastIndex))) ? span("a", s) : span("s", s);
          else if (n) out += span("n", n);
          else if (f) out += KW.has(f) ? span("k", f) : span("f", f);
          else if (w) out += KW.has(w) ? span("k", w) : (w[0] === "@" ? span("t", w) : (/^[A-Z][a-z]/.test(w) ? span("t", w) : esc(w)));
          else out += esc(all);
          last = re.lastIndex;
        }
        return out + esc(src.slice(last));
      }

      const ICON_COPY = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.3"><rect x="5.5" y="5.5" width="8" height="8" rx="1.5"/><path d="M10.5 5.5V3.5a1 1 0 0 0-1-1h-6a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2"/></svg>';
      const ICON_OK = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6"><path d="M3 8.5l3 3 7-7"/></svg>';

      document.querySelectorAll("pre > code").forEach(code => {
        const pre = code.parentElement;
        if (pre.classList.contains("frontmatter")) return;
        const m = (code.className || "").match(/language-([\w+#-]+)/);
        const lang = m ? m[1].toLowerCase() : "";
        const raw = code.textContent;
        if (lang) code.innerHTML = highlight(raw, lang);

        const box = document.createElement("div");
        box.className = "code-block";
        const head = document.createElement("div");
        head.className = "code-head";
        const label = document.createElement("span");
        label.textContent = lang;
        const btn = document.createElement("button");
        btn.className = "code-copy";
        btn.innerHTML = ICON_COPY + "<span>Copiar</span>";
        btn.addEventListener("click", () => {
          window.webkit.messageHandlers.copiar.postMessage(raw);
          btn.innerHTML = ICON_OK + "<span>Copiado</span>";
          setTimeout(() => { btn.innerHTML = ICON_COPY + "<span>Copiar</span>"; }, 1600);
        });
        head.append(label, btn);
        pre.replaceWith(box);
        box.append(head, pre);
      });

      // Sumário lateral
      const heads = Array.from(document.querySelectorAll(".markdown h1, .markdown h2, .markdown h3, .markdown h4"));
      if (heads.length >= 2) {
        const nav = document.createElement("nav");
        nav.className = "outline";
        const bars = document.createElement("div");
        bars.className = "bars";
        const lista = document.createElement("div");
        lista.className = "lista";
        const itens = heads.map(h => {
          const lvl = h.tagName.substring(1);
          const titulo = (h.textContent || "").replace(/^#/, "").trim();
          const bar = document.createElement("div");
          bar.className = "bar l" + lvl;
          bars.appendChild(bar);
          const a = document.createElement("a");
          a.className = "l" + lvl;
          a.textContent = titulo;
          a.title = titulo;
          a.href = "#" + h.id;
          lista.appendChild(a);
          return { h, bar, a };
        });
        nav.append(bars, lista);
        document.body.appendChild(nav);
        const topo = () => (document.querySelector(".breadcrumb")?.offsetHeight || 0) + 24;
        let atual = -1;
        const atualizar = () => {
          let idx = 0;
          for (let i = 0; i < itens.length; i++) {
            if (itens[i].h.getBoundingClientRect().top - topo() <= 4) idx = i; else break;
          }
          if (window.innerHeight + window.scrollY >= document.body.scrollHeight - 2) idx = itens.length - 1;
          if (idx === atual) return;
          if (atual >= 0) { itens[atual].bar.classList.remove("ativo"); itens[atual].a.classList.remove("ativo"); }
          itens[idx].bar.classList.add("ativo"); itens[idx].a.classList.add("ativo");
          atual = idx;
        };
        window.addEventListener("scroll", atualizar, { passive: true });
        window.addEventListener("resize", atualizar);
        atualizar();
      }

      // Busca: marca todas as ocorrências e mostra "n de total"
      let marcas = [], atualIdx = -1, ultimo = null;
      const info = document.createElement("div");
      info.className = "busca-info";
      document.body.appendChild(info);
      const limpar = () => {
        document.querySelectorAll("mark.busca").forEach(m => {
          const p = m.parentNode;
          p.replaceChild(document.createTextNode(m.textContent), m);
          p.normalize();
        });
        marcas = []; atualIdx = -1;
      };
      window.__busca = (termo, dir) => {
        if (termo !== ultimo) {
          limpar();
          ultimo = termo;
          if (termo) {
            const raiz = document.querySelector(".markdown, .fonte") || document.body;
            const walker = document.createTreeWalker(raiz, NodeFilter.SHOW_TEXT, {
              acceptNode: n => n.parentElement.closest(".code-copy, .code-head, .anchor, .outline, script, style")
                ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT
            });
            const nos = [];
            while (walker.nextNode()) nos.push(walker.currentNode);
            const t = termo.toLowerCase();
            for (const no of nos) {
              const texto = no.nodeValue, baixo = texto.toLowerCase();
              if (baixo.length !== texto.length) continue;
              let pos = 0, i, partes = [];
              while ((i = baixo.indexOf(t, pos)) !== -1) {
                if (i > pos) partes.push(document.createTextNode(texto.slice(pos, i)));
                const m = document.createElement("mark");
                m.className = "busca";
                m.textContent = texto.slice(i, i + t.length);
                partes.push(m); marcas.push(m);
                pos = i + t.length;
              }
              if (!partes.length) continue;
              if (pos < texto.length) partes.push(document.createTextNode(texto.slice(pos)));
              const pai = no.parentNode;
              partes.forEach(p => pai.insertBefore(p, no));
              pai.removeChild(no);
            }
          }
          atualIdx = marcas.length ? 0 : -1;
        } else if (marcas.length) {
          atualIdx = (atualIdx + dir + marcas.length) % marcas.length;
        }
        marcas.forEach((m, k) => m.classList.toggle("atual", k === atualIdx));
        if (atualIdx >= 0) marcas[atualIdx].scrollIntoView({ block: "center" });
        if (!termo) { info.style.display = "none"; }
        else {
          info.style.display = "block";
          info.textContent = marcas.length ? (atualIdx + 1) + " de " + marcas.length : "Nada encontrado";
          info.classList.toggle("vazio", !marcas.length);
        }
        return marcas.length;
      };

      document.addEventListener("click", e => {
        const a = e.target.closest && e.target.closest('a[href^="#"]');
        if (!a) return;
        e.preventDefault();
        const id = decodeURIComponent(a.getAttribute("href").slice(1));
        const el = document.getElementById(id);
        if (el) {
          const off = (document.querySelector(".breadcrumb")?.offsetHeight || 0) + 16;
          window.scrollTo({ top: el.getBoundingClientRect().top + window.scrollY - off, behavior: "smooth" });
        }
      }, true);
    })();
    """#
}

/// Evita ciclo de retenção entre o WKUserContentController e a janela.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}
