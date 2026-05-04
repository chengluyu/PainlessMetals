import SwiftUI

@main
struct PainlessMetalsApp: App {
    var body: some Scene {
        WindowGroup("Painless Metals") {
            ContentView()
                .frame(minWidth: 760, minHeight: 360)
        }
        .defaultSize(width: 980, height: 520)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
