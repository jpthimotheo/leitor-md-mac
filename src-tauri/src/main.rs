// Sem janela de terminal no Windows.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    leitor_markdown_lib::run()
}
