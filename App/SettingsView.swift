import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var newSite = ""
    @State private var provider = AIProvider.current
    @State private var apiKey = ""
    @State private var lockDays = 30
    @State private var confirmLock = false
    @State private var breakPerDay = Settings.breakMinutesPerDay

    var body: some View {
        Form {
            Section("Sites behind the robot") {
                Text(model.isLocked ? "Locked: you can add sites, not take them off." : "Pick the sites you want the robot to guard. Adult sites are always blocked.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(SharedConfig.builtInSites, id: \.self) { site in
                    Toggle(site, isOn: Binding(
                        get: { model.enabledSites.contains(site) },
                        set: { on in Settings.setSite(site, on: on); model.refresh() }))
                    .disabled(model.isLocked && model.enabledSites.contains(site))
                }
                ForEach(model.customSites, id: \.self) { site in
                    HStack {
                        Text(site)
                        Spacer()
                        if !model.isLocked {
                            Button("Remove") { Settings.removeSite(site); model.refresh() }
                        }
                    }
                }
                HStack {
                    TextField("Add a site, like news.ycombinator.com", text: $newSite).onSubmit(add)
                    Button("Add", action: add).disabled(newSite.isEmpty)
                }
            }
            Section("AI") {
                Picker("Judge", selection: $provider) {
                    ForEach(AIProvider.allCases) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: provider) { _, p in AIProvider.current = p; apiKey = "" }
                .disabled(model.isLocked)
                if provider != .onDevice {
                    SecureField("API key (kept in your Keychain)", text: $apiKey)
                    Button("Save key") { KeyStore.set(apiKey, for: provider); apiKey = "" }
                }
            }
            Section("Breaks") {
                Stepper("Break allowance: \(breakPerDay) min a day", value: $breakPerDay, in: 0...240, step: 5)
                    .onChange(of: breakPerDay) { _, v in Settings.breakMinutesPerDay = v; breakPerDay = Settings.breakMinutesPerDay }
                Text(model.isLocked ? "Locked: you can lower it, not raise it." : "Ask the robot for a break and it comes out of this, no reason needed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            CapsuleView()
            Section("Lock") {
                if let until = model.lockUntil, model.isLocked {
                    Text("Locked until \(until.formatted(date: .abbreviated, time: .shortened)). Blocking can't be turned off and sites can't be removed until then.")
                }
                Stepper("Lock for \(lockDays) days", value: $lockDays, in: 1...365)
                Button(model.isLocked ? "Extend lock" : "Start lock") { confirmLock = true }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .alert("Lock for \(lockDays) days?", isPresented: $confirmLock) {
            Button("Lock it", role: .destructive) { model.lock(days: lockDays) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't be able to turn blocking off, remove sites, or shorten the lock until it ends.")
        }
    }

    private func add() {
        Settings.addSite(newSite); newSite = ""; model.refresh()
    }
}
