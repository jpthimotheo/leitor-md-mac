import Foundation

// Conversor Markdown -> HTML (CommonMark/GFM simplificado, sem dependências).
// Suporta: títulos (# e sublinhados), parágrafos, ênfase, negrito, tachado,
// código inline e em bloco, citações, listas (aninhadas, numeradas, de tarefas),
// tabelas, linhas horizontais, links, imagens, URLs soltas, HTML embutido
// e front matter YAML.

final class MarkdownConverter {
    private var slugCount: [String: Int] = [:]

    func convert(_ source: String) -> String {
        slugCount = [:]
        var text = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var prefix = ""
        // Front matter YAML
        if text.hasPrefix("---\n") {
            let rest = text.dropFirst(4)
            if let end = rest.range(of: "\n---\n") ?? rest.range(of: "\n...\n") {
                let yaml = String(rest[rest.startIndex..<end.lowerBound])
                prefix = "<pre class=\"frontmatter\"><code>\(escapeHTML(yaml))</code></pre>\n"
                text = String(rest[end.upperBound...])
            }
        }
        let lines = text.components(separatedBy: "\n").map(expandTabs)
        return prefix + parseBlocks(lines, tight: false)
    }

    // MARK: - Blocos

    private func parseBlocks(_ lines: [String], tight: Bool) -> String {
        var out = ""
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }

            // Bloco de código cercado
            if let m = match(line, #"^( {0,3})(`{3,}|~{3,})\s*([^`\s]*).*$"#) {
                let fence = m[2]
                let lang = m[3]
                var code: [String] = []
                i += 1
                while i < lines.count {
                    let l = lines[i]
                    let t = l.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(String(fence.first!)) && t.allSatisfy({ $0 == fence.first! }) && t.count >= fence.count {
                        i += 1
                        break
                    }
                    code.append(removeIndent(l, upTo: m[1].count))
                    i += 1
                }
                let cls = lang.isEmpty ? "" : " class=\"language-\(escapeHTML(lang))\""
                out += "<pre><code\(cls)>\(escapeHTML(code.joined(separator: "\n")))</code></pre>\n"
                continue
            }

            // Título ATX
            if let m = match(line, #"^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$"#) {
                out += heading(level: m[1].count, text: m[2])
                i += 1
                continue
            }

            // Linha horizontal
            if isHR(line) {
                out += "<hr>\n"
                i += 1
                continue
            }

            // Citação
            if match(line, #"^ {0,3}>"#) != nil {
                var inner: [String] = []
                while i < lines.count {
                    let l = lines[i]
                    if let m = match(l, #"^ {0,3}> ?(.*)$"#) {
                        inner.append(m[1])
                    } else if !isBlank(l) && !inner.isEmpty && !isBlank(inner.last!) && !startsBlock(l) {
                        inner.append(l) // continuação preguiçosa
                    } else {
                        break
                    }
                    i += 1
                }
                out += "<blockquote>\n\(parseBlocks(inner, tight: false))</blockquote>\n"
                continue
            }

            // Tabela
            if line.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let header = splitRow(line)
                let aligns = splitRow(lines[i + 1]).map { cell -> String in
                    let c = cell.trimmingCharacters(in: .whitespaces)
                    if c.hasPrefix(":") && c.hasSuffix(":") { return "center" }
                    if c.hasSuffix(":") { return "right" }
                    if c.hasPrefix(":") { return "left" }
                    return ""
                }
                i += 2
                var html = "<table>\n<thead>\n<tr>"
                for (k, cell) in header.enumerated() {
                    html += "<th\(alignAttr(aligns, k))>\(inline(cell))</th>"
                }
                html += "</tr>\n</thead>\n<tbody>\n"
                while i < lines.count, !isBlank(lines[i]), lines[i].contains("|") {
                    let cells = splitRow(lines[i])
                    html += "<tr>"
                    for k in 0..<header.count {
                        let c = k < cells.count ? cells[k] : ""
                        html += "<td\(alignAttr(aligns, k))>\(inline(c))</td>"
                    }
                    html += "</tr>\n"
                    i += 1
                }
                html += "</tbody>\n</table>\n"
                out += "<div class=\"table-wrap\">\(html)</div>\n"
                continue
            }

            // Lista
            if listMarker(line) != nil {
                let (html, next) = parseList(lines, start: i)
                out += html
                i = next
                continue
            }

            // Código indentado
            if line.hasPrefix("    ") {
                var code: [String] = []
                while i < lines.count, lines[i].hasPrefix("    ") || isBlank(lines[i]) {
                    code.append(isBlank(lines[i]) ? "" : String(lines[i].dropFirst(4)))
                    i += 1
                }
                while let last = code.last, last.isEmpty { code.removeLast() }
                out += "<pre><code>\(escapeHTML(code.joined(separator: "\n")))</code></pre>\n"
                continue
            }

            // Bloco HTML
            if match(line, #"^ {0,3}<(/?[a-zA-Z][a-zA-Z0-9-]*[\s/>]|/?[a-zA-Z][a-zA-Z0-9-]*$|!--)"#) != nil {
                var html: [String] = []
                while i < lines.count, !isBlank(lines[i]) {
                    html.append(lines[i])
                    i += 1
                }
                out += html.joined(separator: "\n") + "\n"
                continue
            }

            // Parágrafo (com possível título sublinhado)
            var para: [String] = []
            var setext = 0
            while i < lines.count {
                let l = lines[i]
                if isBlank(l) { break }
                if !para.isEmpty {
                    if match(l, #"^ {0,3}=+[ \t]*$"#) != nil { setext = 1; i += 1; break }
                    if match(l, #"^ {0,3}-+[ \t]*$"#) != nil { setext = 2; i += 1; break }
                    if startsBlock(l) { break }
                    if l.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) { break }
                }
                para.append(l)
                i += 1
            }
            let joined = para.map { $0.drop(while: { $0 == " " }) }.joined(separator: "\n")
            if setext > 0 {
                out += heading(level: setext, text: joined)
            } else if tight {
                out += inline(String(joined)) + "\n"
            } else {
                out += "<p>\(inline(String(joined)))</p>\n"
            }
        }
        return out
    }

    private func parseList(_ lines: [String], start: Int) -> (String, Int) {
        guard let first = listMarker(lines[start]) else { return ("", start + 1) }
        let ordered = first.ordered
        var items: [[String]] = []
        var current: [String] = [first.content]
        var contentIndent = first.contentIndent
        var loose = false
        var i = start + 1

        while i < lines.count {
            let line = lines[i]
            if isBlank(line) {
                // Olha a próxima linha não vazia
                var j = i + 1
                while j < lines.count, isBlank(lines[j]) { j += 1 }
                guard j < lines.count else { break }
                let next = lines[j]
                if indentOf(next) >= contentIndent {
                    current.append("")
                    i += 1
                    continue
                }
                if let m = listMarker(next), m.ordered == ordered, m.indent < contentIndent {
                    loose = true
                    i = j
                    continue
                }
                break
            }
            if let m = listMarker(line), m.indent < contentIndent {
                if m.ordered != ordered { break }
                if current.contains(where: { isBlank($0) }) { loose = true }
                items.append(current)
                current = [m.content]
                contentIndent = m.contentIndent
                i += 1
                continue
            }
            if indentOf(line) >= contentIndent {
                current.append(String(line.dropFirst(contentIndent)))
                i += 1
                continue
            }
            // Continuação preguiçosa do parágrafo
            if let last = current.last, !isBlank(last), !startsBlock(line) {
                current.append(line.trimmingCharacters(in: .whitespaces))
                i += 1
                continue
            }
            break
        }
        items.append(current)
        // Item com linha em branco interna (entre blocos) torna a lista "solta"
        for item in items {
            var trimmed = item
            while let l = trimmed.last, isBlank(l) { trimmed.removeLast() }
            if trimmed.contains(where: { isBlank($0) }) { loose = true }
        }

        let tag = ordered ? "ol" : "ul"
        var startAttr = ""
        if ordered, first.number != 1 { startAttr = " start=\"\(first.number)\"" }
        var hasTasks = false
        var body = ""
        for var item in items {
            var prefix = ""
            if let firstLine = item.first, let m = match(firstLine, #"^\[([ xX])\][ \t]+(.*)$"#) {
                let checked = m[1].lowercased() == "x" ? " checked" : ""
                prefix = "<input type=\"checkbox\" disabled\(checked)> "
                item[0] = m[2]
                hasTasks = true
            }
            let inner = parseBlocks(item, tight: !loose).trimmingCharacters(in: .whitespacesAndNewlines)
            let cls = prefix.isEmpty ? "" : " class=\"task\""
            if loose, inner.hasPrefix("<p>"), !prefix.isEmpty {
                body += "<li\(cls)><p>\(prefix)\(inner.dropFirst(3))</li>\n"
            } else {
                body += "<li\(cls)>\(prefix)\(inner)</li>\n"
            }
        }
        let cls = hasTasks ? " class=\"tasks\"" : ""
        return ("<\(tag)\(startAttr)\(cls)>\n\(body)</\(tag)>\n", i)
    }

    private struct ListMarker {
        let indent: Int
        let ordered: Bool
        let number: Int
        let contentIndent: Int
        let content: String
    }

    private func listMarker(_ line: String) -> ListMarker? {
        guard let m = match(line, #"^( *)([-*+]|\d{1,9}[.)])( +|$)(.*)$"#) else { return nil }
        if isHR(line) { return nil }
        let indent = m[1].count
        let marker = m[2]
        var spaces = m[3].count
        var content = m[4]
        if spaces > 4 { // conteúdo é código indentado
            content = String(repeating: " ", count: spaces - 1) + content
            spaces = 1
        }
        if spaces == 0 { spaces = 1 }
        let ordered = marker.first!.isNumber
        let number = ordered ? Int(marker.dropLast()) ?? 1 : 1
        return ListMarker(indent: indent, ordered: ordered, number: number,
                          contentIndent: indent + marker.count + spaces, content: content)
    }

    private func startsBlock(_ line: String) -> Bool {
        if match(line, #"^ {0,3}(#{1,6}([ \t]|$)|>|`{3,}|~{3,})"#) != nil { return true }
        if isHR(line) { return true }
        if let m = listMarker(line), !m.content.trimmingCharacters(in: .whitespaces).isEmpty {
            return !m.ordered || m.number == 1
        }
        return false
    }

    private func heading(level: Int, text: String) -> String {
        let content = inline(text.trimmingCharacters(in: .whitespaces))
        let id = slug(for: content)
        return "<h\(level) id=\"\(id)\"><a class=\"anchor\" href=\"#\(id)\">#</a>\(content)</h\(level)>\n"
    }

    private func slug(for html: String) -> String {
        let plain = stripTags(html)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .lowercased()
        var s = ""
        for ch in plain {
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" { s.append(ch) }
            else if ch == " " { s.append("-") }
        }
        if s.isEmpty { s = "secao" }
        if let n = slugCount[s] {
            slugCount[s] = n + 1
            return "\(s)-\(n)"
        }
        slugCount[s] = 1
        return s
    }

    // MARK: - Inline

    private func inline(_ source: String) -> String {
        var store: [String] = []
        func ph(_ html: String) -> String {
            store.append(html)
            return "\u{1}\(store.count - 1)\u{2}"
        }
        var s = source

        // Escapes com barra invertida
        s = replace(s, #"\\([\\`*_{}\[\]()#+\-.!|~<>])"#) { ph(escapeHTML($0[1])) }
        // Código inline
        s = replace(s, #"(`+)([\s\S]+?)(?<!`)\1(?!`)"#) {
            var code = $0[2]
            if code.hasPrefix(" ") && code.hasSuffix(" ") && code.trimmingCharacters(in: .whitespaces) != "" {
                code = String(code.dropFirst().dropLast())
            }
            return ph("<code>\(escapeHTML(code.replacingOccurrences(of: "\n", with: " ")))</code>")
        }
        // Autolinks <https://...> e <email@x>
        s = replace(s, #"<((?:https?|ftp|mailto):[^\s<>]+)>"#) {
            let u = escapeHTML($0[1])
            return ph("<a href=\"\(u)\">\(u)</a>")
        }
        s = replace(s, #"<([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})>"#) {
            let u = escapeHTML($0[1])
            return ph("<a href=\"mailto:\(u)\">\(u)</a>")
        }
        // HTML inline
        s = replace(s, #"<!--[\s\S]*?-->|</?[a-zA-Z][a-zA-Z0-9-]*(?:\s+[^<>]*)?/?>"#) { ph($0[0]) }

        s = escapeHTML(s)

        // Quebra de linha forçada (dois espaços ou barra no fim)
        s = replace(s, #"(?: {2,}|\\)\n"#) { _ in ph("<br>") + "\n" }

        // Imagens
        s = replace(s, #"!\[([^\]]*)\]\(\s*<?([^\s)>]*)>?(?:\s+&quot;(.*?)&quot;)?\s*\)"#) {
            let title = $0[3].isEmpty ? "" : " title=\"\($0[3])\""
            return ph("<img src=\"\($0[2])\" alt=\"\(stripTags(restore($0[1], store)))\"\(title)>")
        }
        // Links
        s = replace(s, #"\[((?:[^\[\]]|\[[^\[\]]*\])+)\]\(\s*<?([^\s)>]*(?:\([^\s)]*\)[^\s)>]*)*)>?(?:\s+&quot;(.*?)&quot;)?\s*\)"#) {
            let title = $0[3].isEmpty ? "" : " title=\"\($0[3])\""
            return ph("<a href=\"\($0[2])\"\(title)>") + $0[1] + ph("</a>")
        }
        // URLs soltas
        s = replace(s, #"(?<![\w/"'=])((?:https?://|www\.)[^\s<]*[^\s<.,;:!?)\]'"*_~])"#) {
            let href = $0[1].hasPrefix("www.") ? "http://\($0[1])" : $0[1]
            return ph("<a href=\"\(href)\">\($0[1])</a>")
        }

        // Ênfase
        s = replace(s, #"\*\*\*(?!\s)([\s\S]+?)(?<!\s)\*\*\*"#) { "<strong><em>\($0[1])</em></strong>" }
        s = replace(s, #"\*\*(?!\s)([\s\S]+?)(?<!\s)\*\*"#) { "<strong>\($0[1])</strong>" }
        s = replace(s, #"(?<![\w_])__(?!\s)([\s\S]+?)(?<!\s)__(?![\w_])"#) { "<strong>\($0[1])</strong>" }
        s = replace(s, #"(?<![\w*])\*(?![\s*])([\s\S]+?)(?<![\s*])\*(?![\w*])"#) { "<em>\($0[1])</em>" }
        s = replace(s, #"(?<![\w_])_(?![\s_])([\s\S]+?)(?<![\s_])_(?![\w_])"#) { "<em>\($0[1])</em>" }
        s = replace(s, #"~~(?!\s)([\s\S]+?)(?<!\s)~~"#) { "<del>\($0[1])</del>" }
        s = replace(s, #"==(?!\s)([^=\n]+?)(?<!\s)=="#) { "<mark>\($0[1])</mark>" }

        return restore(s, store)
    }

    private func restore(_ text: String, _ store: [String]) -> String {
        var s = text
        var guardCount = 0
        while s.contains("\u{1}"), guardCount < 10 {
            s = replace(s, "\u{1}(\\d+)\u{2}") { m in
                let n = Int(m[1]) ?? 0
                return n < store.count ? store[n] : ""
            }
            guardCount += 1
        }
        return s
    }

    // MARK: - Utilidades

    private func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " || $0 == "\t" } }

    private func isHR(_ line: String) -> Bool {
        match(line, #"^ {0,3}(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$"#) != nil
    }

    private func isTableSeparator(_ line: String) -> Bool {
        line.contains("-") &&
        match(line, #"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$"#) != nil
    }

    private func splitRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var cur = ""
        var inCode = false
        var prev: Character = " "
        for ch in t {
            if ch == "`" { inCode.toggle() }
            if ch == "|" && !inCode && prev != "\\" {
                cells.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            } else {
                cur.append(ch)
            }
            prev = ch
        }
        cells.append(cur.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private func alignAttr(_ aligns: [String], _ k: Int) -> String {
        guard k < aligns.count, !aligns[k].isEmpty else { return "" }
        return " style=\"text-align:\(aligns[k])\""
    }

    private func indentOf(_ s: String) -> Int { s.prefix(while: { $0 == " " }).count }

    private func removeIndent(_ s: String, upTo n: Int) -> String {
        var count = 0
        var idx = s.startIndex
        while idx < s.endIndex, s[idx] == " ", count < n { idx = s.index(after: idx); count += 1 }
        return String(s[idx...])
    }

    private func expandTabs(_ line: String) -> String {
        guard line.contains("\t") else { return line }
        var out = ""
        var col = 0
        var leading = true
        for ch in line {
            if ch == "\t" && leading {
                let n = 4 - (col % 4)
                out += String(repeating: " ", count: n)
                col += n
            } else {
                if ch != " " { leading = false }
                out.append(ch)
                col += 1
            }
        }
        return out
    }

    private func stripTags(_ s: String) -> String {
        replace(s, "<[^>]*>") { _ in "" }
    }
}

func escapeHTML(_ s: String) -> String {
    var out = ""
    out.reserveCapacity(s.count)
    for ch in s {
        switch ch {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        case "\"": out += "&quot;"
        default: out.append(ch)
        }
    }
    return out
}

private var regexCache: [String: NSRegularExpression] = [:]

private func regex(_ pattern: String) -> NSRegularExpression {
    if let r = regexCache[pattern] { return r }
    let r = try! NSRegularExpression(pattern: pattern, options: [])
    regexCache[pattern] = r
    return r
}

/// Retorna os grupos capturados (índice 0 = casamento inteiro) ou nil.
func match(_ s: String, _ pattern: String) -> [String]? {
    let ns = s as NSString
    guard let m = regex(pattern).firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
    return (0..<m.numberOfRanges).map { k in
        let r = m.range(at: k)
        return r.location == NSNotFound ? "" : ns.substring(with: r)
    }
}

func replace(_ s: String, _ pattern: String, _ f: ([String]) -> String) -> String {
    let ns = s as NSString
    let matches = regex(pattern).matches(in: s, range: NSRange(location: 0, length: ns.length))
    if matches.isEmpty { return s }
    var out = ""
    var last = 0
    for m in matches {
        out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
        let groups = (0..<m.numberOfRanges).map { k -> String in
            let r = m.range(at: k)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
        out += f(groups)
        last = m.range.location + m.range.length
    }
    out += ns.substring(from: last)
    return out
}
