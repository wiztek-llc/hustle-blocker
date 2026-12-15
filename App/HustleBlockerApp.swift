import SwiftUI

@main
struct HustleBlockerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("Hustle Blocker", systemImage: "lock.shield") {
            MenuView().environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Window("What are you here for?", id: "gate") {
            GateView().environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Hustle Blocker Settings", id: "settings") {
            SettingsView().environmentObject(model)
        }
        .windowResizability(.contentSize)
    }
}
