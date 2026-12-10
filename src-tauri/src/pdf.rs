//! "Salvar como PDF" direto para um arquivo, já paginado, sem janela de impressão.
//! Mac: NSPrintOperation do WKWebView com destino "salvar". Windows: PrintToPdf do WebView2.

use std::path::PathBuf;
use tauri::WebviewWindow;

#[cfg(target_os = "macos")]
pub fn export(window: &WebviewWindow, out: PathBuf) -> Result<(), String> {
    use objc2::ffi::NSInteger;
    use objc2::rc::Retained;
    use objc2::runtime::{AnyObject, Bool, Sel};
    use objc2::{class, msg_send};
    use objc2_foundation::{NSRect, NSString, NSURL};
    use std::ffi::c_void;

    #[link(name = "AppKit", kind = "framework")]
    extern "C" {
        static NSPrintJobDisposition: &'static NSString;
        static NSPrintSaveJob: &'static NSString;
        static NSPrintJobSavingURL: &'static NSString;
    }

    window
        .with_webview(move |wv| unsafe {
            let webview = wv.inner() as *mut AnyObject;
            let ns_window = wv.ns_window() as *mut AnyObject;

            let shared: *mut AnyObject = msg_send![class!(NSPrintInfo), sharedPrintInfo];
            let info: Retained<AnyObject> = msg_send![shared, copy];
            let dict: *mut AnyObject = msg_send![&*info, dictionary];
            let url = NSURL::fileURLWithPath(&NSString::from_str(&out.to_string_lossy()));
            let _: () = msg_send![dict, setObject: NSPrintSaveJob as &AnyObject, forKey: NSPrintJobDisposition as &AnyObject];
            let _: () = msg_send![dict, setObject: &*url as &AnyObject, forKey: NSPrintJobSavingURL as &AnyObject];

            let _: () = msg_send![&*info, setTopMargin: 40.0f64];
            let _: () = msg_send![&*info, setBottomMargin: 40.0f64];
            let _: () = msg_send![&*info, setLeftMargin: 40.0f64];
            let _: () = msg_send![&*info, setRightMargin: 40.0f64];
            let _: () = msg_send![&*info, setHorizontalPagination: 1 as NSInteger]; // ajustar à largura
            let _: () = msg_send![&*info, setVerticalPagination: 0 as NSInteger]; // automática
            let _: () = msg_send![&*info, setVerticallyCentered: Bool::NO];
            let _: () = msg_send![&*info, setHorizontallyCentered: Bool::NO];

            let op: *mut AnyObject = msg_send![webview, printOperationWithPrintInfo: &*info];
            let _: () = msg_send![op, setShowsPrintPanel: Bool::NO];
            let _: () = msg_send![op, setShowsProgressPanel: Bool::NO];
            let view: *mut AnyObject = msg_send![op, view];
            let bounds: NSRect = msg_send![webview, bounds];
            let _: () = msg_send![view, setFrame: bounds];
            let _: () = msg_send![
                op,
                runOperationModalForWindow: ns_window,
                delegate: std::ptr::null_mut::<AnyObject>(),
                didRunSelector: None::<Sel>,
                contextInfo: std::ptr::null_mut::<c_void>()
            ];
        })
        .map_err(|e| e.to_string())
}

#[cfg(target_os = "windows")]
pub fn export(window: &WebviewWindow, out: PathBuf) -> Result<(), String> {
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        ICoreWebView2Environment6, ICoreWebView2_7,
    };
    use webview2_com::PrintToPdfCompletedHandler;
    use windows::core::{Interface, HSTRING};

    window
        .with_webview(move |wv| unsafe {
            let result = (|| -> windows::core::Result<()> {
                let core = wv.controller().CoreWebView2()?;
                let core7: ICoreWebView2_7 = core.cast()?;
                let env6: ICoreWebView2Environment6 = wv.environment().cast()?;
                let settings = env6.CreatePrintSettings()?;
                settings.SetShouldPrintBackgrounds(true)?;
                settings.SetShouldPrintHeaderAndFooter(false)?;
                settings.SetMarginTop(0.5)?;
                settings.SetMarginBottom(0.5)?;
                settings.SetMarginLeft(0.5)?;
                settings.SetMarginRight(0.5)?;
                let handler = PrintToPdfCompletedHandler::create(Box::new(|_res, _ok| Ok(())));
                core7.PrintToPdf(&HSTRING::from(out.to_string_lossy().as_ref()), &settings, &handler)?;
                Ok(())
            })();
            if let Err(e) = result {
                eprintln!("Falha ao gerar PDF: {e}");
            }
        })
        .map_err(|e| e.to_string())
}

#[cfg(not(any(target_os = "macos", target_os = "windows")))]
pub fn export(_window: &WebviewWindow, _out: PathBuf) -> Result<(), String> {
    Err("Neste sistema, use Arquivo > Imprimir e escolha salvar em PDF.".into())
}
