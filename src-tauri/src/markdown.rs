//! Conversão de Markdown para HTML (CommonMark + extensões do GitHub) e limpeza do
//! HTML gerado, para que nada dentro de um arquivo consiga rodar código no app.

use pulldown_cmark::{html, CowStr, Event, Options, Parser, Tag, TagEnd};
use std::collections::{HashMap, HashSet};

pub fn render(source: &str) -> String {
    let text = source.replace("\r\n", "\n");
    let (front, body) = split_front_matter(&text);

    let mut opts = Options::empty();
    opts.insert(Options::ENABLE_TABLES);
    opts.insert(Options::ENABLE_TASKLISTS);
    opts.insert(Options::ENABLE_STRIKETHROUGH);
    opts.insert(Options::ENABLE_FOOTNOTES);
    opts.insert(Options::ENABLE_HEADING_ATTRIBUTES);
    opts.insert(Options::ENABLE_GFM);

    let events = with_heading_ids(Parser::new_ext(body, opts).collect());
    let mut out = String::with_capacity(body.len() * 2);
    html::push_html(&mut out, events.into_iter());

    let mut result = String::new();
    if let Some(yaml) = front {
        result.push_str("<pre class=\"frontmatter\"><code>");
        result.push_str(&escape(yaml));
        result.push_str("</code></pre>\n");
    }
    result.push_str(&sanitize(&out));
    result
}

fn split_front_matter(text: &str) -> (Option<&str>, &str) {
    if let Some(rest) = text.strip_prefix("---\n") {
        for end in ["\n---\n", "\n...\n"] {
            if let Some(i) = rest.find(end) {
                return (Some(&rest[..i]), &rest[i + end.len()..]);
            }
        }
        if let Some(stripped) = rest.strip_suffix("\n---") {
            return (Some(stripped), "");
        }
    }
    (None, text)
}

/// Dá um `id` a cada título (ex.: "## Números" -> id="números") para o sumário e os links #.
fn with_heading_ids(events: Vec<Event<'_>>) -> Vec<Event<'_>> {
    let mut used: HashMap<String, usize> = HashMap::new();
    let mut out = Vec::with_capacity(events.len());
    let mut i = 0;
    while i < events.len() {
        if let Event::Start(Tag::Heading { level, id, classes, attrs }) = &events[i] {
            let mut j = i + 1;
            let mut text = String::new();
            while j < events.len() {
                match &events[j] {
                    Event::End(TagEnd::Heading(_)) => break,
                    Event::Text(t) | Event::Code(t) => text.push_str(t),
                    _ => {}
                }
                j += 1;
            }
            let slug = match id {
                Some(explicit) => explicit.to_string(),
                None => unique(slugify(&text), &mut used),
            };
            out.push(Event::Start(Tag::Heading {
                level: *level,
                id: Some(CowStr::from(slug)),
                classes: classes.clone(),
                attrs: attrs.clone(),
            }));
            i += 1;
            continue;
        }
        out.push(events[i].clone());
        i += 1;
    }
    out
}

pub fn slugify(text: &str) -> String {
    let mut s = String::new();
    for ch in text.trim().to_lowercase().chars() {
        if ch.is_alphanumeric() || ch == '-' || ch == '_' {
            s.push(ch);
        } else if ch.is_whitespace() {
            s.push('-');
        }
    }
    if s.is_empty() {
        s.push_str("secao");
    }
    s
}

fn unique(slug: String, used: &mut HashMap<String, usize>) -> String {
    match used.get_mut(&slug) {
        Some(n) => {
            let out = format!("{slug}-{n}");
            *n += 1;
            out
        }
        None => {
            used.insert(slug.clone(), 1);
            slug
        }
    }
}

fn sanitize(html: &str) -> String {
    let tags: HashSet<&str> = [
        "a", "abbr", "b", "blockquote", "br", "code", "dd", "del", "details", "div", "dl", "dt",
        "em", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img", "input", "ins", "kbd", "li",
        "mark", "ol", "p", "pre", "q", "s", "samp", "small", "span", "strong", "sub", "summary",
        "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul", "var", "section",
        "figure", "figcaption", "picture", "source", "center", "font",
    ]
    .into_iter()
    .collect();

    let mut attrs: HashMap<&str, HashSet<&str>> = HashMap::new();
    let mut add = |tag: &'static str, list: &[&'static str]| {
        attrs.insert(tag, list.iter().copied().collect());
    };
    add("a", &["href", "title", "id", "name"]);
    add("img", &["src", "alt", "title", "width", "height", "align"]);
    add("input", &["type", "checked", "disabled"]);
    add("ol", &["start", "type"]);
    add("td", &["style", "align", "colspan", "rowspan"]);
    add("th", &["style", "align", "colspan", "rowspan"]);
    add("code", &["class"]);
    add("pre", &["class"]);
    add("div", &["class", "id", "align"]);
    add("p", &["align"]);
    add("span", &["class"]);
    add("sup", &["class", "id"]);
    add("li", &["id", "class"]);
    add("details", &["open"]);
    add("source", &["srcset", "media", "type"]);
    add("font", &["color"]);
    for h in ["h1", "h2", "h3", "h4", "h5", "h6"] {
        attrs.insert(h, ["id", "align"].into_iter().collect());
    }

    ammonia::Builder::default()
        .tags(tags)
        .tag_attributes(attrs)
        .generic_attributes(HashSet::new())
        .url_schemes(["http", "https", "mailto", "file", "tel"].into_iter().collect())
        .link_rel(None)
        .strip_comments(true)
        .clean(html)
        .to_string()
}

pub fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            _ => out.push(c),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn titulos_ganham_id() {
        let h = render("# Olá Mundo\n\n## Números\n\n## Números\n");
        assert!(h.contains("<h1 id=\"olá-mundo\">"), "{h}");
        assert!(h.contains("<h2 id=\"números\">"), "{h}");
        assert!(h.contains("<h2 id=\"números-1\">"), "{h}");
    }

    #[test]
    fn extensoes_do_github() {
        let h = render("- [x] feito\n- [ ] falta\n\n| a | b |\n|:--|--:|\n| 1 | 2 |\n\n~~velho~~\n");
        assert!(h.contains("type=\"checkbox\""), "{h}");
        assert!(h.contains("checked"), "{h}");
        assert!(h.contains("<table>"), "{h}");
        assert!(h.contains("<del>velho</del>"), "{h}");
    }

    #[test]
    fn codigo_mantem_linguagem() {
        let h = render("```python\nprint('<oi>')\n```\n");
        assert!(h.contains("class=\"language-python\""), "{h}");
        assert!(h.contains("&lt;oi&gt;"), "{h}");
    }

    #[test]
    fn remove_scripts_e_eventos() {
        let h = render("<script>alert(1)</script>\n\n<img src=x onerror=\"alert(1)\">\n\n[x](javascript:alert(1))\n");
        assert!(!h.contains("<script"), "{h}");
        assert!(!h.contains("onerror"), "{h}");
        assert!(!h.contains("javascript:"), "{h}");
    }

    #[test]
    fn front_matter_vira_bloco() {
        let h = render("---\ntitulo: Teste\n---\n# A\n");
        assert!(h.starts_with("<pre class=\"frontmatter\"><code>titulo: Teste"), "{h}");
        assert!(h.contains("<h1 id=\"a\">"), "{h}");
    }
}
