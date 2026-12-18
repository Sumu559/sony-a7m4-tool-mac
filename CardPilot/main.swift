import SwiftUI

@main
struct CardPilotApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(width: 850, height: 740)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
