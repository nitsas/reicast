import AppKit

let app = NSApplication.shared
let coordinator = MainActor.assumeIsolated {
    AppCoordinator()
}
app.delegate = coordinator
app.run()
