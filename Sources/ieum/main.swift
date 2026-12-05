import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.appearance = NSAppearance(named: .darkAqua)
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
