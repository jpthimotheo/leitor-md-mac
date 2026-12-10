import AppKit
import WebKit

// MARK: - Documento

@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    var text = ""
    weak var viewer: ViewerWindowController?

    override class var autosavesInPlace: Bool { false }
    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }

    override func read(from data: Data, ofType typeName: String) throws {
        text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
    }

    override func data(ofType typeName: String) throws -> Data {
        throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError,
                      userInfo: [NSLocalizedDescriptionKey: "O Leitor Markdown só abre arquivos para leitura."])
    }

    override func makeWindowControllers() {
        let wc = ViewerWindowController(document: self)
        viewer = wc
        addWindowController(wc)
    }

    /// Recarrega quando o arquivo muda no disco (ex.: editado em outro programa).
    override func presentedItemDidChange() {
        super.presentedItemDidChange()
        DispatchQueue.main.async { [weak self] in self?.reloadFromDisk() }
    }

    @objc func reloadFromDisk() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        try? read(from: data, ofType: fileType ?? "net.daringfireball.markdown")
        fileModificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        viewer?.render(keepScroll: true)
    }
}

// MARK: - Janela

final class ViewerWindowController: NSWindowController, WKNavigationDelegate, NSToolbarDelegate, NSSearchFieldDelegate, WKScriptMessageHandler {
    private let webView: WKWebView
    private var searchField: NSSearchField?
    private var htmlURL: URL?
    private var pendingScroll: Double?
    private var showingSource = false
    private var modeControl: NSSegmentedControl?
    private var copyItem: NSToolbarItem?
    private var mdDocument: MarkdownDocument? { document as? MarkdownDocument }

    init(document: MarkdownDocument) {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let script = WKUserScript(source: Style.script, injectionTime: .atDocumentEnd,
                                  forMainFrameOnly: true, in: .defaultClient)
        config.userContentController.addUserScript(script)
        webView = WKWebView(frame: .zero, configuration: config)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 1000),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 420, height: 300)
        window.contentView = webView
        window.tabbingMode = .preferred
        window.backgroundColor = Style.fundoJanela
        window.titleVisibility = .hidden
        super.init(window: window)
        config.userContentController.add(WeakScriptHandler(self), contentWorld: .defaultClient, name: "copiar")

        webView.navigationDelegate = self
        webView.allowsMagnification = true
        webView.setValue(false, forKey: "drawsBackground")

        let toolbar = NSToolbar(identifier: "LeitorToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        shouldCascadeWindows = true
        window.setFrameAutosaveName("LeitorMarkdownJanela")
        if window.frame.origin == .zero { window.center() }

        let zoom = UserDefaults.standard.double(forKey: "zoom")
        webView.pageZoom = zoom > 0 ? zoom : 1.0

        render(keepScroll: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let u = htmlURL { try? FileManager.default.removeItem(at: u) }
    }

    func render(keepScroll: Bool) {
        guard let doc = mdDocument else { return }
        let content = showingSource
            ? "<div class=\"fonte\">\(sourceHTML(doc.text))</div>"
            : "<article class=\"markdown\">\(MarkdownConverter().convert(doc.text))</article>"
        let base = doc.fileURL?.deletingLastPathComponent().absoluteString ?? ""
        let title = escapeHTML(doc.displayName ?? "")
        let html = """
        <!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">
        <base href="\(base)"><title>\(title)</title><style>\(Style.css)</style></head>
        <body>\(breadcrumbHTML())\(content)</body></html>
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LeitorMarkdown", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = htmlURL ?? dir.appendingPathComponent(UUID().uuidString + ".html")
        htmlURL = url
        do { try html.write(to: url, atomically: true, encoding: .utf8) } catch { return }

        let load = { [weak self] in
            guard let self else { return }
            self.webView.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        }
        if keepScroll {
            webView.evaluateJavaScript("window.scrollY", in: nil, in: .defaultClient) { [weak self] result in
                if case .success(let value) = result { self?.pendingScroll = value as? Double }
                load()
            }
        } else {
            load()
        }
    }

    /// "Pasta / subpasta / arquivo.md" — cada pasta abre no Finder.
    private func breadcrumbHTML() -> String {
        guard let url = mdDocument?.fileURL else {
            return "<div class=\"breadcrumb\"><span class=\"atual\">\(escapeHTML(mdDocument?.displayName ?? ""))</span></div>"
        }
        var folders: [URL] = []
        var dir = url.deletingLastPathComponent()
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        while dir.path != "/" && dir.standardizedFileURL.path != home && folders.count < 3 {
            folders.insert(dir, at: 0)
            dir = dir.deletingLastPathComponent()
        }
        var parts: [String] = []
        if dir.path != "/" && dir.standardizedFileURL.path != home { parts.append("…") }
        for f in folders {
            parts.append("<a href=\"\(f.absoluteString)\" title=\"Abrir no Finder\">\(escapeHTML(f.lastPathComponent))</a>")
        }
        parts.append("<span class=\"atual\">\(escapeHTML(url.lastPathComponent))</span>")
        return "<div class=\"breadcrumb\" title=\"\(escapeHTML(url.path))\">"
            + parts.joined(separator: "<span class=\"sep\">/</span>") + "</div>"
    }

    /// Markdown puro com número de linha e cores leves.
    private func sourceHTML(_ text: String) -> String {
        var rows = ""
        var inFence = false
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            var cls = ""
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                cls = "s-f"; inFence.toggle()
            } else if inFence {
                cls = "s-c"
            } else if trimmed.hasPrefix("#") {
                cls = "s-h"
            } else if trimmed.hasPrefix(">") {
                cls = "s-q"
            }
            var content = escapeHTML(line)
            if cls.isEmpty, let m = match(line, #"^(\s*)([-*+]|\d+[.)])(\s.*)$"#) {
                content = escapeHTML(m[1]) + "<span class=\"s-l\">\(escapeHTML(m[2]))</span>" + escapeHTML(m[3])
            }
            let span = cls.isEmpty ? content : "<span class=\"\(cls)\">\(content)</span>"
            rows += "<tr><td class=\"ln\">\(i + 1)</td><td class=\"lc\">\(span.isEmpty ? " " : span)</td></tr>"
        }
        return "<table>\(rows)</table>"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let y = pendingScroll {
            webView.evaluateJavaScript("window.scrollTo(0, \(y))", in: nil, in: .defaultClient)
            pendingScroll = nil
        }
        if let term = searchField?.stringValue, !term.isEmpty { runSearch(dir: 0) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.navigationType == .linkActivated, let url = action.request.url else {
            decisionHandler(.allow); return
        }
        decisionHandler(.cancel)

        let docDir = mdDocument?.fileURL?.deletingLastPathComponent().standardizedFileURL.path
        if url.isFileURL {
            let path = url.standardizedFileURL.path
            // Âncora dentro do próprio documento (#secao)
            if let frag = url.fragment, path == docDir || path == htmlURL?.path || path == mdDocument?.fileURL?.path {
                let id = frag.removingPercentEncoding ?? frag
                let js = "var e=document.getElementById(\(jsString(id)));if(e){e.scrollIntoView({behavior:'smooth'})}"
                webView.evaluateJavaScript(js, in: nil, in: .defaultClient)
                return
            }
            let ext = url.pathExtension.lowercased()
            if ["md", "markdown", "mdown", "mkd", "mkdn"].contains(ext) {
                let clean = URL(fileURLWithPath: url.path)
                NSDocumentController.shared.openDocument(withContentsOf: clean, display: true) { _, _, error in
                    if let error { NSApp.presentError(error) }
                }
                return
            }
            NSWorkspace.shared.open(URL(fileURLWithPath: url.path))
            return
        }
        NSWorkspace.shared.open(url)
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "copiar", let text = message.body as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(arr.dropFirst().dropLast())
    }

    // MARK: Ações

    @objc func zoomIn(_ sender: Any?) { setZoom(webView.pageZoom * 1.1) }
    @objc func zoomOut(_ sender: Any?) { setZoom(webView.pageZoom / 1.1) }
    @objc func zoomReset(_ sender: Any?) { setZoom(1.0) }

    private func setZoom(_ z: CGFloat) {
        let v = min(max(z, 0.5), 3.0)
        webView.pageZoom = v
        UserDefaults.standard.set(Double(v), forKey: "zoom")
    }

    @objc func reload(_ sender: Any?) { mdDocument?.reloadFromDisk() }

    @objc func modeChanged(_ sender: NSSegmentedControl) { setSource(sender.selectedSegment == 1) }
    @objc func showPreview(_ sender: Any?) { setSource(false) }
    @objc func showSource(_ sender: Any?) { setSource(true) }

    private func setSource(_ on: Bool) {
        modeControl?.selectedSegment = on ? 1 : 0
        guard on != showingSource else { return }
        showingSource = on
        render(keepScroll: false)
    }

    @objc func copyMarkdown(_ sender: Any?) {
        guard let text = mdDocument?.text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copyItem?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Copiado")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.copyItem?.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "Copiar")
        }
    }

    @objc func printDocument(_ sender: Any?) {
        guard let window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 36; info.bottomMargin = 36; info.leftMargin = 36; info.rightMargin = 36
        info.isVerticallyCentered = false
        let op = webView.printOperation(with: info)
        op.view?.frame = webView.bounds
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    @objc func revealInFinder(_ sender: Any?) {
        if let url = mdDocument?.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc func openInEditor(_ sender: Any?) {
        guard let url = mdDocument?.fileURL else { return }
        let te = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([url], withApplicationAt: te, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc func focusSearch(_ sender: Any?) {
        guard let field = searchField else { return }
        window?.makeFirstResponder(field)
        field.selectText(nil)
    }

    @objc func findNext(_ sender: Any?) { find(backwards: false) }
    @objc func findPrevious(_ sender: Any?) { find(backwards: true) }

    @objc func searchChanged(_ sender: NSSearchField) { runSearch(dir: 0) }

    /// Digitar no campo já busca (sem precisar de Enter).
    func controlTextDidChange(_ obj: Notification) { runSearch(dir: 0) }

    private func find(backwards: Bool) {
        if searchField?.stringValue.isEmpty ?? true { focusSearch(nil); return }
        runSearch(dir: backwards ? -1 : 1, beepIfNone: true)
    }

    /// Marca todas as ocorrências na página; dir 0 = nova busca, 1 = próxima, -1 = anterior.
    private func runSearch(dir: Int, beepIfNone: Bool = false) {
        let term = searchField?.stringValue ?? ""
        let js = "window.__busca ? window.__busca(\(jsString(term)), \(dir)) : -1"
        webView.evaluateJavaScript(js, in: nil, in: .defaultClient) { result in
            if beepIfNone, case .success(let v) = result, (v as? Int ?? 0) <= 0 { NSSound.beep() }
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) {
            find(backwards: NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false)
            return true
        }
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            searchField?.stringValue = ""
            runSearch(dir: 0)
            window?.makeFirstResponder(webView)
            return true
        }
        return false
    }

    // MARK: Barra de ferramentas

    private static let searchID = NSToolbarItem.Identifier("busca")
    private static let modeID = NSToolbarItem.Identifier("modo")
    private static let copyID = NSToolbarItem.Identifier("copiar")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .space, Self.searchID, Self.modeID, Self.copyID]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.searchID, Self.modeID, Self.copyID]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if id == Self.modeID {
            let eye = NSImage(systemSymbolName: "eye", accessibilityDescription: "Prévia")!
            let code = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: "Código-fonte")!
            let seg = NSSegmentedControl(images: [eye, code], trackingMode: .selectOne,
                                         target: self, action: #selector(modeChanged(_:)))
            seg.selectedSegment = showingSource ? 1 : 0
            seg.setToolTip("Prévia (Cmd+1)", forSegment: 0)
            seg.setToolTip("Código-fonte (Cmd+2)", forSegment: 1)
            modeControl = seg
            let item = NSToolbarItem(itemIdentifier: id)
            item.view = seg
            item.label = "Visualização"
            return item
        }
        if id == Self.copyID {
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "Copiar")
            item.label = "Copiar"
            item.toolTip = "Copiar o Markdown do arquivo (Shift+Cmd+C)"
            item.isBordered = true
            item.target = self
            item.action = #selector(copyMarkdown(_:))
            copyItem = item
            return item
        }
        guard id == Self.searchID else { return nil }
        let item = NSSearchToolbarItem(itemIdentifier: id)
        item.searchField.placeholderString = "Buscar no texto"
        item.searchField.sendsWholeSearchString = false
        item.searchField.sendsSearchStringImmediately = true
        item.searchField.target = self
        item.searchField.action = #selector(searchChanged(_:))
        item.searchField.delegate = self
        searchField = item.searchField
        return item
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MenuBuilder.build()
        Updater.shared.checkOnLaunch()
        // Sem arquivo aberto pelo Finder? Mostra o seletor de arquivos.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if NSDocumentController.shared.documents.isEmpty {
                NSDocumentController.shared.openDocument(nil)
            }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NSDocumentController.shared.openDocument(nil) }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    @objc func showHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Leitor Markdown"
        alert.informativeText = """
        Abra arquivos .md pelo menu Arquivo > Abrir (Cmd+O), arrastando o arquivo para o ícone do app \
        ou clicando com o botão direito no Finder > Abrir com > Leitor Markdown.

        O documento é atualizado sozinho quando o arquivo é alterado em outro programa.

        Atalhos: Cmd+F buscar, Cmd+G próximo, Cmd+ / Cmd- zoom, Cmd+R recarregar, Cmd+P imprimir.
        """
        alert.runModal()
    }
}

enum MenuBuilder {
    static func build() -> NSMenu {
        let main = NSMenu()
        let appName = "Leitor Markdown"

        let app = submenu(main, appName)
        app.addItem(withTitle: "Sobre o \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let upd = app.addItem(withTitle: "Procurar Atualizações…", action: #selector(Updater.checkFromMenu(_:)), keyEquivalent: "")
        upd.target = Updater.shared
        let auto = app.addItem(withTitle: "Procurar Atualizações Automaticamente", action: #selector(Updater.toggleAuto(_:)), keyEquivalent: "")
        auto.target = Updater.shared
        auto.state = Updater.shared.autoCheck ? .on : .off
        app.addItem(.separator())
        let services = NSMenu()
        app.addItem(withTitle: "Serviços", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        app.addItem(.separator())
        app.addItem(withTitle: "Ocultar \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Ocultar Outros", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Mostrar Tudo", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Encerrar \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(main, "Arquivo")
        file.addItem(withTitle: "Abrir…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        let recentItem = file.addItem(withTitle: "Abrir Recente", action: nil, keyEquivalent: "")
        let recent = NSMenu(title: "Abrir Recente")
        let sel = NSSelectorFromString("_setMenuName:")
        if recent.responds(to: sel) { recent.perform(sel, with: "NSRecentDocumentsMenu") }
        recent.addItem(withTitle: "Limpar Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        recentItem.submenu = recent
        file.addItem(.separator())
        file.addItem(withTitle: "Fechar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Recarregar", action: #selector(ViewerWindowController.reload(_:)), keyEquivalent: "r")
        file.addItem(.separator())
        file.addItem(withTitle: "Mostrar no Finder", action: #selector(ViewerWindowController.revealInFinder(_:)), keyEquivalent: "")
        let edit = file.addItem(withTitle: "Abrir no TextEdit", action: #selector(ViewerWindowController.openInEditor(_:)), keyEquivalent: "e")
        edit.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: "Imprimir…", action: #selector(ViewerWindowController.printDocument(_:)), keyEquivalent: "p")

        let editMenu = submenu(main, "Editar")
        editMenu.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let copyAll = editMenu.addItem(withTitle: "Copiar Markdown do Arquivo", action: #selector(ViewerWindowController.copyMarkdown(_:)), keyEquivalent: "c")
        copyAll.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(withTitle: "Selecionar Tudo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Buscar…", action: #selector(ViewerWindowController.focusSearch(_:)), keyEquivalent: "f")
        editMenu.addItem(withTitle: "Buscar Próximo", action: #selector(ViewerWindowController.findNext(_:)), keyEquivalent: "g")
        let prev = editMenu.addItem(withTitle: "Buscar Anterior", action: #selector(ViewerWindowController.findPrevious(_:)), keyEquivalent: "g")
        prev.keyEquivalentModifierMask = [.command, .shift]

        let view = submenu(main, "Visualizar")
        view.addItem(withTitle: "Prévia", action: #selector(ViewerWindowController.showPreview(_:)), keyEquivalent: "1")
        view.addItem(withTitle: "Código-fonte", action: #selector(ViewerWindowController.showSource(_:)), keyEquivalent: "2")
        view.addItem(.separator())
        view.addItem(withTitle: "Aumentar Texto", action: #selector(ViewerWindowController.zoomIn(_:)), keyEquivalent: "+")
        let zoomInAlt = view.addItem(withTitle: "Aumentar Texto", action: #selector(ViewerWindowController.zoomIn(_:)), keyEquivalent: "=")
        zoomInAlt.isAlternate = false
        zoomInAlt.isHidden = true
        zoomInAlt.allowsKeyEquivalentWhenHidden = true
        view.addItem(withTitle: "Diminuir Texto", action: #selector(ViewerWindowController.zoomOut(_:)), keyEquivalent: "-")
        view.addItem(withTitle: "Tamanho Real", action: #selector(ViewerWindowController.zoomReset(_:)), keyEquivalent: "0")
        view.addItem(.separator())
        let fs = view.addItem(withTitle: "Tela Cheia", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]

        let window = submenu(main, "Janela")
        window.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Trazer Tudo para a Frente", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        let help = submenu(main, "Ajuda")
        help.addItem(withTitle: "Como usar o Leitor Markdown", action: #selector(AppDelegate.showHelp(_:)), keyEquivalent: "?")
        NSApp.helpMenu = help

        return main
    }

    private static func submenu(_ main: NSMenu, _ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        main.addItem(item)
        return menu
    }
}

// MARK: - Início

let delegate = AppDelegate()
let application = NSApplication.shared
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
