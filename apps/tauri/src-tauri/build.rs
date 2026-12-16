fn main() {
    // The Objective-C helper (light appearance, window ordering, WKWebView snapshots) exists only on macOS.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rerun-if-changed=src/macos_helper.m");
        cc::Build::new()
            .file("src/macos_helper.m")
            .flag("-fobjc-arc")
            .compile("macos_helper");
        println!("cargo:rustc-link-lib=framework=AppKit");
        println!("cargo:rustc-link-lib=framework=WebKit");
    }
    tauri_build::build();
}
