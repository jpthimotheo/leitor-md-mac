import AppKit

/// Procura versões novas nas Releases do GitHub e se atualiza sozinho.
/// Fluxo: consulta a última Release, compara com a versão do app, baixa o .zip,
/// confere o pacote, troca o app no lugar e reabre com os mesmos arquivos.
final class Updater: NSObject {
    static let shared = Updater()

    static let repo = "jpthimotheo/leitor-md-mac"
    private let autoKey = "procurarAtualizacoesAutomaticamente"
    private let skipKey = "versaoPulada"
    private var checking = false

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoKey) }
    }

    // MARK: Menu

    @objc func checkFromMenu(_ sender: Any?) { check(userInitiated: true) }

    @objc func toggleAuto(_ sender: NSMenuItem) {
        autoCheck.toggle()
        sender.state = autoCheck ? .on : .off
    }

    func checkOnLaunch() {
        guard autoCheck else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.check(userInitiated: false) }
    }

    // MARK: Verificação

    private struct Release {
        let version: String
        let notes: String
        let zipURL: URL?
        let pageURL: URL?
    }

    func check(userInitiated: Bool) {
        guard !checking else { return }
        checking = true
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("LeitorMarkdown", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20

        URLSession.shared.dataTask(with: req) { data, response, error in
            let release = data.flatMap(Self.parse)
            DispatchQueue.main.async {
                self.checking = false
                guard let release else {
                    if userInitiated {
                        let status = (response as? HTTPURLResponse)?.statusCode
                        let detail = status == 404 ? "Ainda não há nenhuma versão publicada."
                            : (error?.localizedDescription ?? "Resposta inesperada do GitHub.")
                        self.alert("Não foi possível procurar atualizações", detail)
                    }
                    return
                }
                self.handle(release, userInitiated: userInitiated)
            }
        }.resume()
    }

    private static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { return nil }
        let assets = json["assets"] as? [[String: Any]] ?? []
        let zip = assets.first { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }
        return Release(
            version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
            notes: (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            zipURL: (zip?["browser_download_url"] as? String).flatMap(URL.init(string:)),
            pageURL: (json["html_url"] as? String).flatMap(URL.init(string:)))
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func handle(_ release: Release, userInitiated: Bool) {
        guard Self.isNewer(release.version, than: currentVersion) else {
            if userInitiated {
                alert("Você já tem a versão mais recente", "Leitor Markdown \(currentVersion).")
            }
            return
        }
        if !userInitiated, UserDefaults.standard.string(forKey: skipKey) == release.version { return }

        let a = NSAlert()
        a.messageText = "Nova versão do Leitor Markdown"
        var info = "A versão \(release.version) está disponível. Você tem a \(currentVersion)."
        if !release.notes.isEmpty {
            let notes = release.notes.count > 700 ? String(release.notes.prefix(700)) + "…" : release.notes
            info += "\n\nNovidades:\n\(notes)"
        }
        a.informativeText = info
        a.addButton(withTitle: "Atualizar Agora")
        a.addButton(withTitle: "Depois")
        a.addButton(withTitle: "Pular Esta Versão")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if let url = release.zipURL { download(url, page: release.pageURL) }
            else if let page = release.pageURL { NSWorkspace.shared.open(page) }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: skipKey)
        default:
            break
        }
    }

    // MARK: Instalação

    private func download(_ url: URL, page: URL?) {
        let fail: (String) -> Void = { msg in
            DispatchQueue.main.async {
                let a = NSAlert()
                a.messageText = "Não foi possível atualizar"
                a.informativeText = msg + "\n\nVocê pode baixar a versão nova pela página do GitHub."
                a.addButton(withTitle: "Abrir Página")
                a.addButton(withTitle: "Fechar")
                if a.runModal() == .alertFirstButtonReturn, let page { NSWorkspace.shared.open(page) }
            }
        }

        URLSession.shared.downloadTask(with: url) { tmp, response, error in
            guard let tmp, (response as? HTTPURLResponse)?.statusCode == 200 else {
                fail(error?.localizedDescription ?? "O download falhou."); return
            }
            do {
                let work = FileManager.default.temporaryDirectory
                    .appendingPathComponent("LeitorMarkdown-atualizacao-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let zip = work.appendingPathComponent("app.zip")
                try FileManager.default.moveItem(at: tmp, to: zip)
                let out = work.appendingPathComponent("novo", isDirectory: true)
                guard Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else {
                    fail("Não consegui descompactar o arquivo baixado."); return
                }
                let items = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)
                guard let app = items.first(where: { $0.pathExtension == "app" }),
                      Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
                    fail("O arquivo baixado não é o Leitor Markdown."); return
                }
                guard Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0 else {
                    fail("O app baixado está corrompido."); return
                }
                DispatchQueue.main.async { self.install(app, work: work, fail: fail) }
            } catch {
                fail(error.localizedDescription)
            }
        }.resume()
    }

    private func install(_ newApp: URL, work: URL, fail: (String) -> Void) {
        let target = Bundle.main.bundleURL
        let parent = target.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else {
            fail("Sem permissão para gravar em \(parent)."); return
        }
        let files = NSDocumentController.shared.documents.compactMap { $0.fileURL?.path }
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let reopen = files.isEmpty ? "open \(q(target.path))" : "open -a \(q(target.path)) " + files.map(q).joined(separator: " ")
        let script = """
        #!/bin/sh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        T=\(q(target.path))
        rm -rf "$T.antigo"
        if mv "$T" "$T.antigo" && /usr/bin/ditto \(q(newApp.path)) "$T"; then
          rm -rf "$T.antigo"
        else
          rm -rf "$T"; mv "$T.antigo" "$T"
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$T" 2>/dev/null
        \(reopen)
        rm -rf \(q(work.path))
        """
        let scriptURL = work.appendingPathComponent("instalar.sh")
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [scriptURL.path]
            try p.run()
        } catch {
            fail(error.localizedDescription); return
        }
        NSApp.terminate(nil)
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
