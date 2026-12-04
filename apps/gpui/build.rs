fn main() {
    println!("cargo:rerun-if-changed=src/macos_helper.m");
    cc::Build::new()
        .file("src/macos_helper.m")
        .flag("-fobjc-arc")
        .compile("gpui_macos_helper");
    println!("cargo:rustc-link-lib=framework=AppKit");
    println!("cargo:rustc-link-lib=framework=QuartzCore");
    println!("cargo:rustc-link-lib=framework=Metal");
}
