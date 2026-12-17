fn main() {
    // The AppKit/Metal helper is macOS-only; Windows needs only a manifest (see src/main.rs for the Windows helpers).
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        // GPUI's Windows platform imports TaskDialogIndirect, which only Common Controls 6 exports; an executable gets
        // that version through its application manifest (without it, Windows refuses to start the program).
        println!("cargo:rustc-link-arg-bins=/MANIFEST:EMBED");
        println!(
            "cargo:rustc-link-arg-bins=/MANIFESTDEPENDENCY:type='win32' name='Microsoft.Windows.Common-Controls' \
             version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'"
        );
        return;
    }
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("macos") {
        return;
    }
    println!("cargo:rerun-if-changed=src/macos_helper.m");
    cc::Build::new()
        .file("src/macos_helper.m")
        .flag("-fobjc-arc")
        .compile("gpui_macos_helper");
    println!("cargo:rustc-link-lib=framework=AppKit");
    println!("cargo:rustc-link-lib=framework=QuartzCore");
    println!("cargo:rustc-link-lib=framework=Metal");
}
