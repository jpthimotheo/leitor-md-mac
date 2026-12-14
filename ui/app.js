// Leitor Markdown — tela do documento (roda dentro da janela do Tauri).
(function () {
  "use strict";
  const T = window.__TAURI__;
  const invoke = T.core.invoke;
  const listen = T.event.listen;
  const $ = (id) => document.getElementById(id);

  let doc = null;          // documento carregado
  let modo = "previa";     // "previa" | "fonte"
  let primeiraCarga = true;

  // ---------- Cores no código (mesmo realce da versão 1) ----------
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

  // ---------- Utilidades ----------
  const alturaTopo = () => (document.querySelector(".topo")?.offsetHeight || 0);

  function aviso(msg, acao, aoClicar) {
    const el = $("aviso");
    el.innerHTML = "";
    const m = document.createElement("span");
    m.className = "msg";
    m.textContent = msg;
    el.appendChild(m);
    if (acao) {
      const b = document.createElement("button");
      b.textContent = acao;
      b.onclick = aoClicar;
      el.appendChild(b);
    }
    el.classList.add("visivel");
    clearTimeout(aviso.t);
    aviso.t = setTimeout(() => el.classList.remove("visivel"), acao ? 6000 : 2600);
  }

  function modal(titulo, texto, botoes) {
    return new Promise((resolve) => {
      $("modal-titulo").textContent = titulo;
      $("modal-texto").textContent = texto;
      const area = $("modal-botoes");
      area.innerHTML = "";
      botoes.forEach((b, i) => {
        const el = document.createElement("button");
        el.textContent = b.texto;
        el.className = b.principal ? "primario" : "secundario";
        el.onclick = () => { $("modal").hidden = true; resolve(b.valor ?? i); };
        area.appendChild(el);
      });
      $("modal").hidden = false;
      area.lastChild?.focus();
    });
  }

  // ---------- Carregar e desenhar ----------
  async function carregar(manterPosicao) {
    const y = manterPosicao ? window.scrollY : 0;
    try {
      doc = await invoke("carregar");
    } catch (e) {
      aviso(String(e));
      return;
    }
    document.documentElement.classList.toggle("mac", doc.sistema === "mac");
    const vazio = !doc.caminho;
    $("boas-vindas").hidden = !vazio;
    $("migalhas").hidden = vazio;
    ["btn-copiar", "btn-pdf", "btn-previa", "btn-fonte", "busca"].forEach((id) => ($(id).disabled = vazio));
    if (vazio) {
      $("conteudo").innerHTML = "";
      removerSumario();
      return;
    }
    document.title = doc.nome;
    desenharMigalhas();
    desenhar();
    if (manterPosicao) window.scrollTo(0, y);
    const termo = $("busca").value;
    if (termo) buscar(termo, 0, false);
    if (primeiraCarga) {
      primeiraCarga = false;
      invoke("pronto");
    }
  }

  function desenharMigalhas() {
    const nav = $("migalhas");
    nav.innerHTML = "";
    nav.title = doc.caminho;
    doc.migalhas.forEach((m, i) => {
      if (i > 0) {
        const s = document.createElement("span");
        s.className = "sep";
        s.textContent = "/";
        s.setAttribute("data-tauri-drag-region", "");
        nav.appendChild(s);
      }
      if (m.caminho) {
        const a = document.createElement("a");
        a.textContent = m.nome;
        a.title = "Abrir a pasta";
        a.href = "#";
        a.onclick = (e) => { e.preventDefault(); invoke("revelar", { caminho: m.caminho }); };
        nav.appendChild(a);
      } else {
        const s = document.createElement("span");
        s.textContent = m.nome;
        if (i === doc.migalhas.length - 1) s.className = "atual";
        s.setAttribute("data-tauri-drag-region", "");
        nav.appendChild(s);
      }
    });
  }

  function desenhar() {
    $("btn-previa").classList.toggle("ativo", modo === "previa");
    $("btn-fonte").classList.toggle("ativo", modo === "fonte");
    marcas = []; atualIdx = -1; ultimo = null;
    const alvo = $("conteudo");
    if (modo === "fonte") {
      alvo.innerHTML = '<div class="fonte">' + codigoFonte(doc.fonte) + "</div>";
      removerSumario();
      return;
    }
    alvo.innerHTML = '<article class="markdown">' + doc.html + "</article>";
    ajustarImagens(alvo);
    linkificar(alvo.querySelector(".markdown"));
    blocosDeCodigo(alvo);
    montarSumario();
  }

  function codigoFonte(texto) {
    const linhas = texto.replace(/\r\n/g, "\n").split("\n");
    let cerca = false, html = "<table>";
    linhas.forEach((l, i) => {
      const t = l.trim();
      let cls = "", conteudo = esc(l);
      if (t.startsWith("```") || t.startsWith("~~~")) { cls = "s-f"; cerca = !cerca; }
      else if (cerca) cls = "s-c";
      else if (t.startsWith("#")) cls = "s-h";
      else if (t.startsWith(">")) cls = "s-q";
      else {
        const m = l.match(/^(\s*)([-*+]|\d+[.)])(\s.*)$/);
        if (m) conteudo = esc(m[1]) + '<span class="s-l">' + esc(m[2]) + "</span>" + esc(m[3]);
      }
      if (cls) conteudo = '<span class="' + cls + '">' + conteudo + "</span>";
      html += '<tr><td class="ln">' + (i + 1) + '</td><td class="lc">' + (conteudo || " ") + "</td></tr>";
    });
    return html + "</table>";
  }

  function caminhoAbsoluto(src) {
    if (/^(https?:|data:|blob:|asset:)/i.test(src)) return null;
    let p = decodeURIComponent(src.replace(/^file:\/\//i, ""));
    const sep = doc.sistema === "windows" ? "\\" : "/";
    const absoluto = /^([a-zA-Z]:[\\/]|[\\/])/.test(p);
    if (!absoluto) p = doc.pasta + sep + p.replace(/\//g, sep);
    return p;
  }

  function ajustarImagens(raiz) {
    raiz.querySelectorAll("img[src]").forEach((img) => {
      const abs = caminhoAbsoluto(img.getAttribute("src"));
      if (abs) img.src = T.core.convertFileSrc(abs);
    });
  }

  function linkificar(raiz) {
    if (!raiz) return;
    const walker = document.createTreeWalker(raiz, NodeFilter.SHOW_TEXT, {
      acceptNode: (n) => n.parentElement.closest("a, code, pre") ? NodeFilter.FILTER_REJECT
        : /https?:\/\/|www\./.test(n.nodeValue) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT,
    });
    const nos = [];
    while (walker.nextNode()) nos.push(walker.currentNode);
    const re = /((?:https?:\/\/|www\.)[^\s<]*[^\s<.,;:!?)\]'"*_~])/g;
    nos.forEach((no) => {
      const partes = no.nodeValue.split(re);
      if (partes.length < 2) return;
      const frag = document.createDocumentFragment();
      partes.forEach((p, i) => {
        if (i % 2 === 1) {
          const a = document.createElement("a");
          a.href = p.startsWith("www.") ? "http://" + p : p;
          a.textContent = p;
          frag.appendChild(a);
        } else if (p) frag.appendChild(document.createTextNode(p));
      });
      no.replaceWith(frag);
    });
  }

  function blocosDeCodigo(raiz) {
    raiz.querySelectorAll("pre > code").forEach((code) => {
      const pre = code.parentElement;
      if (pre.classList.contains("frontmatter")) return;
      const m = (code.className || "").match(/language-([\w+#-]+)/);
      const lang = m ? m[1].toLowerCase() : "";
      const bruto = code.textContent;
      if (lang) code.innerHTML = highlight(bruto, lang);
      const caixa = document.createElement("div");
      caixa.className = "code-block";
      const topo = document.createElement("div");
      topo.className = "code-head";
      const rotulo = document.createElement("span");
      rotulo.textContent = lang;
      const btn = document.createElement("button");
      btn.className = "code-copy";
      btn.innerHTML = ICON_COPY + "<span>Copiar</span>";
      btn.addEventListener("click", async () => {
        await invoke("copiar", { texto: bruto });
        btn.innerHTML = ICON_OK + "<span>Copiado</span>";
        setTimeout(() => (btn.innerHTML = ICON_COPY + "<span>Copiar</span>"), 1600);
      });
      topo.append(rotulo, btn);
      pre.replaceWith(caixa);
      caixa.append(topo, pre);
    });
  }

  // ---------- Sumário lateral ----------
  let sumarioScroll = null;
  function removerSumario() {
    document.querySelector(".outline")?.remove();
    if (sumarioScroll) window.removeEventListener("scroll", sumarioScroll);
    sumarioScroll = null;
  }

  function montarSumario() {
    removerSumario();
    const titulos = Array.from(document.querySelectorAll(".markdown h1, .markdown h2, .markdown h3, .markdown h4"));
    if (titulos.length < 2) return;
    const nav = document.createElement("nav");
    nav.className = "outline";
    const barras = document.createElement("div");
    barras.className = "bars";
    const lista = document.createElement("div");
    lista.className = "lista";
    const itens = titulos.map((h) => {
      const nivel = h.tagName.substring(1);
      const texto = (h.textContent || "").trim();
      const bar = document.createElement("div");
      bar.className = "bar l" + nivel;
      barras.appendChild(bar);
      const a = document.createElement("a");
      a.className = "l" + nivel;
      a.textContent = texto;
      a.title = texto;
      a.href = "#" + h.id;
      lista.appendChild(a);
      return { h, bar, a };
    });
    nav.append(barras, lista);
    document.body.appendChild(nav);
    let atual = -1;
    const atualizar = () => {
      let idx = 0;
      for (let i = 0; i < itens.length; i++) {
        if (itens[i].h.getBoundingClientRect().top - alturaTopo() - 24 <= 4) idx = i; else break;
      }
      if (window.innerHeight + window.scrollY >= document.body.scrollHeight - 2) idx = itens.length - 1;
      if (idx === atual) return;
      if (atual >= 0) { itens[atual].bar.classList.remove("ativo"); itens[atual].a.classList.remove("ativo"); }
      itens[idx].bar.classList.add("ativo");
      itens[idx].a.classList.add("ativo");
      atual = idx;
    };
    sumarioScroll = atualizar;
    window.addEventListener("scroll", atualizar, { passive: true });
    atualizar();
  }

  function irPara(id) {
    const el = document.getElementById(id);
    if (!el) return;
    window.scrollTo({ top: el.getBoundingClientRect().top + window.scrollY - alturaTopo() - 16, behavior: "smooth" });
  }

  // ---------- Busca ----------
  let marcas = [], atualIdx = -1, ultimo = null;
  function limparBusca() {
    document.querySelectorAll("mark.busca").forEach((m) => {
      const p = m.parentNode;
      p.replaceChild(document.createTextNode(m.textContent), m);
      p.normalize();
    });
    marcas = []; atualIdx = -1;
  }

  function buscar(termo, dir, rolar = true) {
    if (termo !== ultimo) {
      limparBusca();
      ultimo = termo;
      if (termo) {
        const raiz = document.querySelector(".markdown, .fonte") || $("conteudo");
        const walker = document.createTreeWalker(raiz, NodeFilter.SHOW_TEXT, {
          acceptNode: (n) => n.parentElement.closest(".code-copy, .code-head, .anchor, .ln")
            ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT,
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
          partes.forEach((p) => no.parentNode.insertBefore(p, no));
          no.parentNode.removeChild(no);
        }
      }
      atualIdx = marcas.length ? 0 : -1;
    } else if (marcas.length) {
      atualIdx = (atualIdx + dir + marcas.length) % marcas.length;
    }
    marcas.forEach((m, k) => m.classList.toggle("atual", k === atualIdx));
    if (rolar && atualIdx >= 0) marcas[atualIdx].scrollIntoView({ block: "center" });
    const info = $("busca-info");
    info.textContent = !termo ? "" : marcas.length ? atualIdx + 1 + " de " + marcas.length : "Nada encontrado";
    info.classList.toggle("vazio", !!termo && !marcas.length);
    return marcas.length;
  }

  const campo = $("busca");
  campo.addEventListener("input", () => buscar(campo.value, 0));
  campo.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); buscar(campo.value, e.shiftKey ? -1 : 1); }
    if (e.key === "Escape") { campo.value = ""; buscar("", 0); campo.blur(); }
  });

  // ---------- Ações ----------
  function definirModo(m) {
    if (!doc || !doc.caminho || modo === m) return;
    modo = m;
    window.scrollTo(0, 0);
    desenhar();
    if (campo.value) buscar(campo.value, 0);
  }

  async function copiarArquivo() {
    if (!doc?.caminho) return;
    await invoke("copiar", { texto: doc.fonte });
    const b = $("btn-copiar");
    const antes = b.innerHTML;
    b.innerHTML = ICON_OK.replace('viewBox="0 0 16 16"', 'viewBox="0 0 16 16" style="width:16px;height:16px"');
    setTimeout(() => (b.innerHTML = antes), 1500);
    aviso("Markdown copiado");
  }

  async function salvarPdf() {
    if (!doc?.caminho) return;
    if (campo.value) { campo.value = ""; buscar("", 0); }
    try {
      const destino = await invoke("salvar_pdf");
      if (destino) aviso("Gerando o PDF…");
    } catch (e) {
      aviso(String(e));
    }
  }

  let zoom = parseFloat(localStorage.getItem("zoom") || "1");
  function aplicarZoom(z) {
    zoom = Math.min(3, Math.max(0.5, z));
    localStorage.setItem("zoom", String(zoom));
    $("conteudo").style.zoom = zoom;
  }
  aplicarZoom(zoom);

  async function atualizacoes(manual) {
    let info;
    try {
      info = await invoke("procurar_atualizacao");
    } catch (e) {
      if (manual) modal("Não foi possível procurar atualizações", String(e), [{ texto: "OK", principal: true }]);
      return;
    }
    if (!info) {
      if (manual) {
        const v = await invoke("versao");
        modal("Você já tem a versão mais recente", "Leitor Markdown " + v + ".", [{ texto: "OK", principal: true }]);
      }
      return;
    }
    if (!manual && localStorage.getItem("versaoPulada") === info.versao) return;
    let texto = "A versão " + info.versao + " está disponível. Você tem a " + info.atual + ".";
    if (info.notas) texto += "\n\nNovidades:\n" + (info.notas.length > 700 ? info.notas.slice(0, 700) + "…" : info.notas);
    const escolha = await modal("Nova versão do Leitor Markdown", texto, [
      { texto: "Pular Esta Versão", valor: "pular" },
      { texto: "Depois", valor: "depois" },
      { texto: "Atualizar Agora", valor: "atualizar", principal: true },
    ]);
    if (escolha === "pular") localStorage.setItem("versaoPulada", info.versao);
    if (escolha === "atualizar") {
      aviso("Baixando a atualização…");
      try {
        await invoke("instalar_atualizacao");
      } catch (e) {
        modal("Não foi possível atualizar", String(e), [{ texto: "OK", principal: true }]);
      }
    }
  }

  $("btn-previa").onclick = () => definirModo("previa");
  $("btn-fonte").onclick = () => definirModo("fonte");
  $("btn-copiar").onclick = copiarArquivo;
  $("btn-pdf").onclick = salvarPdf;
  $("btn-abrir").onclick = () => invoke("abrir");

  // Links: âncoras rolam aqui; o resto o app decide (navegador, outro .md, arquivo).
  document.addEventListener("click", (e) => {
    const a = e.target.closest && e.target.closest("a[href]");
    if (!a || a.closest("#migalhas")) return;
    e.preventDefault();
    const href = a.getAttribute("href");
    if (href.startsWith("#")) { irPara(decodeURIComponent(href.slice(1))); return; }
    invoke("abrir_link", { href }).catch((err) => aviso(String(err)));
  }, true);

  // Arrastar arquivos para a janela.
  T.webview.getCurrentWebview().onDragDropEvent((ev) => {
    const tipo = ev.payload.type;
    $("soltar").hidden = !(tipo === "enter" || tipo === "over");
    if (tipo === "drop") invoke("abrir_caminhos", { caminhos: ev.payload.paths || [] });
  });

  listen("menu", (ev) => {
    switch (ev.payload) {
      case "pdf": salvarPdf(); break;
      case "imprimir": invoke("imprimir"); break;
      case "recarregar": carregar(true); break;
      case "revelar": if (doc?.caminho) invoke("revelar", { caminho: doc.caminho }); break;
      case "copiar_md": copiarArquivo(); break;
      case "buscar": campo.focus(); campo.select(); break;
      case "proximo": campo.value ? buscar(campo.value, 1) : campo.focus(); break;
      case "anterior": campo.value ? buscar(campo.value, -1) : campo.focus(); break;
      case "previa": definirModo("previa"); break;
      case "fonte": definirModo("fonte"); break;
      case "zoom_mais": aplicarZoom(zoom * 1.1); break;
      case "zoom_menos": aplicarZoom(zoom / 1.1); break;
      case "zoom_normal": aplicarZoom(1); break;
      case "atualizacoes": atualizacoes(true); break;
    }
  });

  let recarga = null;
  listen("arquivo-alterado", () => { clearTimeout(recarga); recarga = setTimeout(() => carregar(true), 150); });
  listen("recarregar", () => { modo = "previa"; carregar(false); });
  listen("pdf-salvo", (ev) => {
    const [ok, caminho] = ev.payload;
    if (ok) aviso("PDF salvo: " + caminho.split(/[\\/]/).pop(), "Mostrar", () => invoke("revelar", { caminho }));
    else aviso("Não foi possível gerar o PDF.");
  });

  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && !$("modal").hidden) $("modal-botoes").firstChild?.click();
  });

  carregar(false);
  // Uma janela por vez procura atualização ao abrir o app.
  if (!sessionStorage.getItem("verificou")) {
    sessionStorage.setItem("verificou", "1");
    if (T.window.getCurrentWindow().label === "doc-0") setTimeout(() => atualizacoes(false), 2500);
  }
})();
