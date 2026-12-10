mod markdown;
mod pdf;

use notify::{RecursiveMode, Watcher};
use serde::Serialize;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri::menu::{AboutMetadata, Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;
use tauri_plugin_updater::UpdaterExt;

const EXTENSOES: [&str; 5] = ["md", "markdown", "mdown", "mkd", "mkdn"];

#[derive(Default)]
struct Estado {
    docs: Mutex<HashMap<String, Option<PathBuf>>>,
    vigias: Mutex<HashMap<String, notify::RecommendedWatcher>>,
    contador: AtomicUsize,
    /// Conversão pela linha de comando: (janela, arquivo PDF de saída).
    pdf_cli: Mutex<Option<(String, PathBuf)>>,
}

#[derive(Serialize)]
struct Migalha {
    nome: String,
    caminho: Option<String>,
}

#[derive(Serialize)]
struct Documento {
    caminho: Option<String>,
    nome: String,
    pasta: Option<String>,
    migalhas: Vec<Migalha>,
    html: String,
    fonte: String,
    sistema: &'static str,
}

fn sistema() -> &'static str {
    if cfg!(target_os = "macos") {
        "mac"
    } else if cfg!(target_os = "windows") {
        "windows"
    } else {
        "linux"
    }
}

fn eh_markdown(p: &Path) -> bool {
    p.extension()
        .and_then(|e| e.to_str())
        .map(|e| EXTENSOES.contains(&e.to_lowercase().as_str()))
        .unwrap_or(false)
}

fn ler_texto(p: &Path) -> Result<String, String> {
    let bytes = std::fs::read(p).map_err(|e| format!("Não consegui ler o arquivo: {e}"))?;
    Ok(match String::from_utf8(bytes) {
        Ok(s) => s,
        Err(e) => e.into_bytes().iter().map(|&b| b as char).collect(), // Latin-1
    })
}

fn migalhas(app: &AppHandle, caminho: &Path) -> Vec<Migalha> {
    let casa = app.path().home_dir().ok();
    let mut pastas = Vec::new();
    let mut atual = caminho.parent();
    while let Some(p) = atual {
        if p.parent().is_none() || Some(p) == casa.as_deref() || pastas.len() >= 3 {
            break;
        }
        pastas.insert(0, p.to_path_buf());
        atual = p.parent();
    }
    let mut out = Vec::new();
    if let Some(p) = atual {
        if p.parent().is_some() && Some(p) != casa.as_deref() {
            out.push(Migalha { nome: "…".into(), caminho: None });
        }
    }
    for p in pastas {
        out.push(Migalha {
            nome: p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default(),
            caminho: Some(p.to_string_lossy().into_owned()),
        });
    }
    out.push(Migalha {
        nome: caminho.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default(),
        caminho: None,
    });
    out
}

// MARK: Janelas

fn abrir_janela(app: &AppHandle, caminho: Option<PathBuf>) {
    let estado = app.state::<Estado>();

    // Reaproveita uma janela vazia (tela de boas-vindas), se houver.
    if let Some(p) = &caminho {
        let vazia = estado
            .docs
            .lock()
            .unwrap()
            .iter()
            .find(|(_, v)| v.is_none())
            .map(|(k, _)| k.clone());
        if let Some(label) = vazia {
            if let Some(w) = app.get_webview_window(&label) {
                definir_documento(app, &label, Some(p.clone()));
                let _ = w.emit("recarregar", ());
                let _ = w.set_focus();
                return;
            }
        }
        // Mesmo arquivo já aberto: só traz a janela para frente.
        let aberta = estado
            .docs
            .lock()
            .unwrap()
            .iter()
            .find(|(_, v)| v.as_deref() == Some(p.as_path()))
            .map(|(k, _)| k.clone());
        if let Some(label) = aberta {
            if let Some(w) = app.get_webview_window(&label) {
                let _ = w.set_focus();
                return;
            }
        }
    }

    let n = estado.contador.fetch_add(1, Ordering::SeqCst);
    let label = format!("doc-{n}");
    let titulo = caminho
        .as_ref()
        .and_then(|p| p.file_name())
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "Leitor Markdown".into());

    #[allow(unused_mut)]
    let mut builder = WebviewWindowBuilder::new(app, &label, WebviewUrl::App("index.html".into()))
        .title(&titulo)
        .inner_size(940.0, 1000.0)
        .min_inner_size(440.0, 320.0)
        .visible(false);
    #[cfg(target_os = "macos")]
    {
        builder = builder
            .title_bar_style(tauri::TitleBarStyle::Overlay)
            .hidden_title(true);
    }
    estado.docs.lock().unwrap().insert(label.clone(), None);
    match builder.build() {
        Ok(w) => {
            definir_documento(app, &label, caminho);
            let _ = w.show();
            let _ = w.set_focus();
        }
        Err(e) => eprintln!("Falha ao abrir janela: {e}"),
    }
}

fn definir_documento(app: &AppHandle, label: &str, caminho: Option<PathBuf>) {
    let estado = app.state::<Estado>();
    estado.docs.lock().unwrap().insert(label.to_string(), caminho.clone());
    if let Some(w) = app.get_webview_window(label) {
        let titulo = caminho
            .as_ref()
            .and_then(|p| p.file_name())
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "Leitor Markdown".into());
        let _ = w.set_title(&titulo);
    }
    vigiar(app, label, caminho);
}

/// Recarrega o documento quando o arquivo é alterado em outro programa.
fn vigiar(app: &AppHandle, label: &str, caminho: Option<PathBuf>) {
    let estado = app.state::<Estado>();
    estado.vigias.lock().unwrap().remove(label);
    let Some(arquivo) = caminho else { return };
    let Some(pasta) = arquivo.parent().map(Path::to_path_buf) else { return };
    let handle = app.clone();
    let alvo = label.to_string();
    let nome = arquivo.file_name().map(|n| n.to_os_string());
    let ultimo = Mutex::new(Instant::now() - Duration::from_secs(1));
    let vigia = notify::recommended_watcher(move |res: notify::Result<notify::Event>| {
        let Ok(ev) = res else { return };
        if !matches!(ev.kind, notify::EventKind::Modify(_) | notify::EventKind::Create(_)) {
            return;
        }
        if !ev.paths.iter().any(|p| p.file_name().map(|n| n.to_os_string()) == nome) {
            return;
        }
        let mut u = ultimo.lock().unwrap();
        if u.elapsed() < Duration::from_millis(150) {
            return;
        }
        *u = Instant::now();
        let _ = handle.emit_to(alvo.as_str(), "arquivo-alterado", ());
    });
    if let Ok(mut v) = vigia {
        if v.watch(&pasta, RecursiveMode::NonRecursive).is_ok() {
            estado.vigias.lock().unwrap().insert(label.to_string(), v);
        }
    }
}

fn janela_em_foco(app: &AppHandle) -> Option<WebviewWindow> {
    let janelas = app.webview_windows();
    janelas
        .values()
        .find(|w| w.is_focused().unwrap_or(false))
        .or_else(|| janelas.values().next())
        .cloned()
}

fn abrir_dialogo(app: &AppHandle) {
    let handle = app.clone();
    app.dialog()
        .file()
        .set_title("Abrir arquivo Markdown")
        .add_filter("Markdown", &EXTENSOES)
        .pick_files(move |arquivos| {
            for f in arquivos.unwrap_or_default() {
                if let Ok(p) = f.into_path() {
                    abrir_janela(&handle, Some(p));
                }
            }
        });
}

fn abrir_argumentos(app: &AppHandle, args: &[String], cwd: Option<&Path>) -> bool {
    let mut abriu = false;
    for a in args.iter().filter(|a| !a.starts_with('-')) {
        let mut p = PathBuf::from(a);
        if p.is_relative() {
            if let Some(c) = cwd {
                p = c.join(p);
            }
        }
        if p.is_file() {
            abrir_janela(app, Some(p));
            abriu = true;
        }
    }
    abriu
}

// MARK: Comandos chamados pela tela

#[tauri::command]
fn carregar(window: WebviewWindow, app: AppHandle) -> Result<Documento, String> {
    let caminho = app.state::<Estado>().docs.lock().unwrap().get(window.label()).cloned().flatten();
    let Some(p) = caminho else {
        return Ok(Documento {
            caminho: None,
            nome: "Leitor Markdown".into(),
            pasta: None,
            migalhas: vec![],
            html: String::new(),
            fonte: String::new(),
            sistema: sistema(),
        });
    };
    let fonte = ler_texto(&p)?;
    Ok(Documento {
        caminho: Some(p.to_string_lossy().into_owned()),
        nome: p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default(),
        pasta: p.parent().map(|d| d.to_string_lossy().into_owned()),
        migalhas: migalhas(&app, &p),
        html: markdown::render(&fonte),
        fonte,
        sistema: sistema(),
    })
}

#[tauri::command]
async fn abrir(app: AppHandle) {
    abrir_dialogo(&app);
}

#[tauri::command]
async fn abrir_caminhos(app: AppHandle, caminhos: Vec<String>) {
    for c in caminhos {
        let p = PathBuf::from(c);
        if p.is_file() && eh_markdown(&p) {
            abrir_janela(&app, Some(p));
        }
    }
}

#[tauri::command]
async fn abrir_link(window: WebviewWindow, app: AppHandle, href: String) -> Result<(), String> {
    let lower = href.to_lowercase();
    if lower.starts_with("http://") || lower.starts_with("https://") || lower.starts_with("mailto:") {
        return app.opener().open_url(href, None::<&str>).map_err(|e| e.to_string());
    }
    let sem_ancora = href.split('#').next().unwrap_or("").to_string();
    if sem_ancora.is_empty() {
        return Ok(());
    }
    let decodificado = percent_encoding::percent_decode_str(sem_ancora.trim_start_matches("file://"))
        .decode_utf8_lossy()
        .into_owned();
    let doc = app.state::<Estado>().docs.lock().unwrap().get(window.label()).cloned().flatten();
    let base = doc.as_deref().and_then(Path::parent).map(Path::to_path_buf).unwrap_or_default();
    let alvo = if Path::new(&decodificado).is_absolute() {
        PathBuf::from(&decodificado)
    } else {
        base.join(&decodificado)
    };
    if !alvo.exists() {
        return Err(format!("Arquivo não encontrado: {}", alvo.display()));
    }
    if alvo.is_file() && eh_markdown(&alvo) {
        abrir_janela(&app, Some(alvo));
        return Ok(());
    }
    app.opener()
        .open_path(alvo.to_string_lossy(), None::<&str>)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn revelar(app: AppHandle, caminho: String) -> Result<(), String> {
    let p = PathBuf::from(&caminho);
    if p.is_dir() {
        app.opener().open_path(caminho, None::<&str>).map_err(|e| e.to_string())
    } else {
        app.opener().reveal_item_in_dir(p).map_err(|e| e.to_string())
    }
}

#[tauri::command]
fn copiar(app: AppHandle, texto: String) -> Result<(), String> {
    use tauri_plugin_clipboard_manager::ClipboardExt;
    app.clipboard().write_text(texto).map_err(|e| e.to_string())
}

#[tauri::command]
fn imprimir(window: WebviewWindow) -> Result<(), String> {
    window.print().map_err(|e| e.to_string())
}

#[tauri::command]
async fn salvar_pdf(window: WebviewWindow, app: AppHandle) -> Result<Option<String>, String> {
    let doc = app.state::<Estado>().docs.lock().unwrap().get(window.label()).cloned().flatten();
    let Some(doc) = doc else { return Ok(None) };
    let nome = doc
        .file_stem()
        .map(|s| format!("{}.pdf", s.to_string_lossy()))
        .unwrap_or_else(|| "documento.pdf".into());
    let mut dialogo = app
        .dialog()
        .file()
        .set_title("Salvar como PDF")
        .set_file_name(&nome)
        .add_filter("PDF", &["pdf"]);
    if let Some(pasta) = doc.parent() {
        dialogo = dialogo.set_directory(pasta);
    }
    let Some(destino) = dialogo.blocking_save_file().and_then(|f| f.into_path().ok()) else {
        return Ok(None);
    };
    let destino = if destino.extension().is_none() { destino.with_extension("pdf") } else { destino };
    gerar_pdf(&app, &window, destino.clone(), false)?;
    Ok(Some(destino.to_string_lossy().into_owned()))
}

/// Gera o PDF e avisa a tela quando o arquivo estiver pronto.
fn gerar_pdf(app: &AppHandle, window: &WebviewWindow, destino: PathBuf, sair: bool) -> Result<(), String> {
    let _ = std::fs::remove_file(&destino);
    pdf::export(window, destino.clone())?;
    let handle = app.clone();
    let label = window.label().to_string();
    std::thread::spawn(move || {
        let inicio = Instant::now();
        let mut tamanho = 0;
        let mut estavel = 0;
        while inicio.elapsed() < Duration::from_secs(30) {
            std::thread::sleep(Duration::from_millis(200));
            let t = std::fs::metadata(&destino).map(|m| m.len()).unwrap_or(0);
            if t > 0 && t == tamanho {
                estavel += 1;
                if estavel >= 3 {
                    break;
                }
            } else {
                estavel = 0;
            }
            tamanho = t;
        }
        let ok = tamanho > 0;
        let _ = handle.emit_to(label.as_str(), "pdf-salvo", (ok, destino.to_string_lossy().into_owned()));
        if sair {
            if ok {
                println!("PDF salvo em {}", destino.display());
            } else {
                eprintln!("Não foi possível gerar o PDF.");
            }
            handle.exit(if ok { 0 } else { 1 });
        }
    });
    Ok(())
}

/// A tela avisa quando terminou de desenhar o documento (usado na conversão pela linha de comando).
#[tauri::command]
fn pronto(window: WebviewWindow, app: AppHandle) {
    let job = app.state::<Estado>().pdf_cli.lock().unwrap().clone();
    if let Some((label, destino)) = job {
        if label == window.label() {
            app.state::<Estado>().pdf_cli.lock().unwrap().take();
            let w = window.clone();
            let handle = app.clone();
            std::thread::spawn(move || {
                std::thread::sleep(Duration::from_millis(400));
                if let Err(e) = gerar_pdf(&handle, &w, destino, true) {
                    eprintln!("{e}");
                    handle.exit(1);
                }
            });
        }
    }
}

#[derive(Serialize, Clone)]
struct Atualizacao {
    versao: String,
    atual: String,
    notas: String,
}

#[tauri::command]
async fn procurar_atualizacao(app: AppHandle) -> Result<Option<Atualizacao>, String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    match updater.check().await {
        Ok(Some(u)) => Ok(Some(Atualizacao {
            versao: u.version.clone(),
            atual: u.current_version.clone(),
            notas: u.body.clone().unwrap_or_default(),
        })),
        Ok(None) => Ok(None),
        Err(e) => Err(format!("Não foi possível procurar atualizações: {e}")),
    }
}

#[tauri::command]
async fn instalar_atualizacao(app: AppHandle) -> Result<(), String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    let Some(u) = updater.check().await.map_err(|e| e.to_string())? else {
        return Err("Nenhuma atualização encontrada.".into());
    };
    u.download_and_install(|_, _| {}, || {}).await.map_err(|e| e.to_string())?;
    app.restart();
}

#[tauri::command]
fn versao(app: AppHandle) -> String {
    app.package_info().version.to_string()
}

// MARK: Menus

fn montar_menu(app: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let item = |id: &str, texto: &str, atalho: Option<&str>| MenuItem::with_id(app, id, texto, true, atalho);
    let sep = || PredefinedMenuItem::separator(app);

    let arquivo = Submenu::with_items(
        app,
        "Arquivo",
        true,
        &[
            &item("abrir", "Abrir…", Some("CmdOrCtrl+O"))?,
            &sep()?,
            &item("pdf", "Salvar como PDF…", Some("CmdOrCtrl+Shift+S"))?,
            &item("imprimir", "Imprimir…", Some("CmdOrCtrl+P"))?,
            &sep()?,
            &item("recarregar", "Recarregar", Some("CmdOrCtrl+R"))?,
            &item("revelar", "Mostrar na Pasta", None)?,
            &sep()?,
            &PredefinedMenuItem::close_window(app, Some("Fechar"))?,
        ],
    )?;
    let editar = Submenu::with_items(
        app,
        "Editar",
        true,
        &[
            &PredefinedMenuItem::copy(app, Some("Copiar"))?,
            &PredefinedMenuItem::select_all(app, Some("Selecionar Tudo"))?,
            &item("copiar_md", "Copiar Markdown do Arquivo", Some("CmdOrCtrl+Shift+C"))?,
            &sep()?,
            &item("buscar", "Buscar…", Some("CmdOrCtrl+F"))?,
            &item("proximo", "Buscar Próximo", Some("CmdOrCtrl+G"))?,
            &item("anterior", "Buscar Anterior", Some("CmdOrCtrl+Shift+G"))?,
        ],
    )?;
    let ver = Submenu::with_items(
        app,
        "Visualizar",
        true,
        &[
            &item("previa", "Prévia", Some("CmdOrCtrl+1"))?,
            &item("fonte", "Código-fonte", Some("CmdOrCtrl+2"))?,
            &sep()?,
            &item("zoom_mais", "Aumentar Texto", Some("CmdOrCtrl+="))?,
            &item("zoom_menos", "Diminuir Texto", Some("CmdOrCtrl+-"))?,
            &item("zoom_normal", "Tamanho Real", Some("CmdOrCtrl+0"))?,
            &sep()?,
            &PredefinedMenuItem::fullscreen(app, Some("Tela Cheia"))?,
        ],
    )?;
    let janela = Submenu::with_items(
        app,
        "Janela",
        true,
        &[&PredefinedMenuItem::minimize(app, Some("Minimizar"))?, &PredefinedMenuItem::maximize(app, Some("Zoom"))?],
    )?;
    let ajuda = Submenu::with_items(
        app,
        "Ajuda",
        true,
        &[&item("atualizacoes", "Procurar Atualizações…", None)?],
    )?;

    #[cfg(target_os = "macos")]
    {
        let sobre = AboutMetadata {
            name: Some("Leitor Markdown".into()),
            version: Some(app.package_info().version.to_string()),
            copyright: Some("Licença MIT".into()),
            ..Default::default()
        };
        let principal = Submenu::with_items(
            app,
            "Leitor Markdown",
            true,
            &[
                &PredefinedMenuItem::about(app, Some("Sobre o Leitor Markdown"), Some(sobre))?,
                &item("atualizacoes_mac", "Procurar Atualizações…", None)?,
                &sep()?,
                &PredefinedMenuItem::services(app, Some("Serviços"))?,
                &sep()?,
                &PredefinedMenuItem::hide(app, Some("Ocultar Leitor Markdown"))?,
                &PredefinedMenuItem::hide_others(app, Some("Ocultar Outros"))?,
                &PredefinedMenuItem::show_all(app, Some("Mostrar Tudo"))?,
                &sep()?,
                &PredefinedMenuItem::quit(app, Some("Encerrar Leitor Markdown"))?,
            ],
        )?;
        return Menu::with_items(app, &[&principal, &arquivo, &editar, &ver, &janela, &ajuda]);
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = AboutMetadata::default();
        Menu::with_items(app, &[&arquivo, &editar, &ver, &janela, &ajuda])
    }
}

// MARK: Início

pub fn run() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let pdf_cli = args.iter().position(|a| a == "--pdf").and_then(|i| {
        let saida = args.get(i + 1)?;
        let entrada = args.get(i + 2)?;
        Some((PathBuf::from(saida), PathBuf::from(entrada)))
    });

    #[allow(unused_mut)]
    let mut builder = tauri::Builder::default();
    #[cfg(any(target_os = "windows", target_os = "linux"))]
    {
        builder = builder.plugin(tauri_plugin_single_instance::init(|app, argv, cwd| {
            let args: Vec<String> = argv.into_iter().skip(1).collect();
            if !abrir_argumentos(app, &args, Some(Path::new(&cwd))) {
                if let Some(w) = janela_em_foco(app) {
                    let _ = w.set_focus();
                } else {
                    abrir_janela(app, None);
                }
            }
        }));
    }

    let app = builder
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(Estado::default())
        .menu(|app| montar_menu(app))
        .on_menu_event(|app, ev| {
            let id = ev.id().0.as_str();
            match id {
                "abrir" => abrir_dialogo(app),
                "atualizacoes_mac" => {
                    if let Some(w) = janela_em_foco(app) {
                        let _ = w.emit("menu", "atualizacoes");
                    }
                }
                outro => {
                    if let Some(w) = janela_em_foco(app) {
                        let _ = w.emit("menu", outro);
                    }
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            carregar,
            abrir,
            abrir_caminhos,
            abrir_link,
            revelar,
            copiar,
            imprimir,
            salvar_pdf,
            pronto,
            procurar_atualizacao,
            instalar_atualizacao,
            versao
        ])
        .setup(move |app| {
            let handle = app.handle().clone();
            if let Some((saida, entrada)) = pdf_cli.clone() {
                let saida = if saida.is_relative() { std::env::current_dir()?.join(saida) } else { saida };
                let entrada = if entrada.is_relative() { std::env::current_dir()?.join(entrada) } else { entrada };
                let label = format!("doc-{}", app.state::<Estado>().contador.load(Ordering::SeqCst));
                *app.state::<Estado>().pdf_cli.lock().unwrap() = Some((label, saida));
                abrir_janela(&handle, Some(entrada));
                return Ok(());
            }
            let abriu = abrir_argumentos(&handle, &args, std::env::current_dir().ok().as_deref());
            if !abriu {
                // No Mac, o arquivo clicado no Finder chega logo depois (evento Opened).
                std::thread::spawn(move || {
                    std::thread::sleep(Duration::from_millis(700));
                    let h = handle.clone();
                    let _ = handle.run_on_main_thread(move || {
                        if h.webview_windows().is_empty() {
                            abrir_janela(&h, None);
                        }
                    });
                });
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("erro ao iniciar o Leitor Markdown");

    app.run(|app, event| match event {
        #[cfg(target_os = "macos")]
        tauri::RunEvent::Opened { urls } => {
            for url in urls {
                if let Ok(p) = url.to_file_path() {
                    abrir_janela(app, Some(p));
                }
            }
        }
        #[cfg(target_os = "macos")]
        tauri::RunEvent::Reopen { has_visible_windows, .. } => {
            if !has_visible_windows {
                abrir_janela(app, None);
            }
        }
        tauri::RunEvent::WindowEvent { label, event: tauri::WindowEvent::Destroyed, .. } => {
            let estado = app.state::<Estado>();
            estado.docs.lock().unwrap().remove(&label);
            estado.vigias.lock().unwrap().remove(&label);
        }
        tauri::RunEvent::ExitRequested { api, code, .. } => {
            // No Mac o app continua aberto sem janelas, como os apps nativos.
            if cfg!(target_os = "macos") && code.is_none() {
                api.prevent_exit();
            }
        }
        _ => {}
    });
}
