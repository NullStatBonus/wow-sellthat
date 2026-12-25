fn main() {
    // File Explorer, shortcuts and the taskbar read the icon from the .exe file.
    #[cfg(windows)]
    winresource::WindowsResource::new()
        .set_icon("assets/icon.ico")
        .set("ProductName", "SellThat Companion")
        .set("FileDescription", "SellThat Companion")
        .compile()
        .expect("add the icon to the .exe file");
}
