import AppKit

let app = NSApplication.shared
let desktop = Desktop()
app.setActivationPolicy(.accessory)
app.delegate = desktop
app.run()
