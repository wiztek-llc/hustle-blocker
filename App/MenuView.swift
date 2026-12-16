import SwiftUI

struct MenuView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Blocking on", isOn: Binding(get: { model.filterOn }, set: { model.setFilter($0) }))
                .toggleStyle(.switch)
            Label(model.extensionAlive ? "Chrome robot connected" : "Chrome robot not connected",
                  systemImage: model.extensionAlive ? "checkmark.circle" : "circle.dashed")
                .font(.caption)
            Label(model.safeSearchOn ? "SafeSearch locked on" : "SafeSearch off: allow it in System Settings › Network › Filters",
                  systemImage: model.safeSearchOn ? "checkmark.shield" : "exclamationmark.shield")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            if let until = model.lockUntil, model.isLocked {
                Label("Locked until \(until.formatted(date: .abbreviated, time: .shortened))", systemImage: "lock.fill").font(.caption)
            }
            if !model.status.isEmpty {
                Text(model.status).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.status.hasPrefix("Approve") {
                    Button("Open System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    }
                }
            }
            Divider()
            Text("Active passes").font(.headline)
            if model.passes.isEmpty { Text("None. Social media is locked.").foregroundStyle(.secondary) }
            ForEach(model.passes) { p in
                VStack(alignment: .leading) {
                    Text("\(p.site): \(p.intent)").lineLimit(1)
                    Text(p.expires, style: .timer).font(.caption).monospacedDigit()
                }
            }
            if !model.passes.isEmpty { Button("End all passes now") { PassStore.revokeAll(); model.refresh() } }
            Divider()
            Button("Ask for a pass…") { openWindow(id: "gate"); NSApp.activate(ignoringOtherApps: true) }
            if model.enabledSites.isEmpty && model.customSites.isEmpty {
                Text("No sites behind the robot yet. Pick some in Settings.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Breaks left today: \(Settings.breakLeftToday) of \(Settings.breakMinutesPerDay) min").font(.caption)
            Text("Last 7 days: \(weekStats)").font(.caption).foregroundStyle(.secondary)
            Divider()
            Button("Settings…") { openWindow(id: "settings"); NSApp.activate(ignoringOtherApps: true) }
            if !model.isLocked { Button("Quit") { NSApp.terminate(nil) } }
        }
        .padding(14)
        .frame(width: 300)
        .onChange(of: model.pendingGate) { _, now in
            if now { model.pendingGate = false; openWindow(id: "gate"); NSApp.activate(ignoringOtherApps: true) }
        }
    }

    private var weekStats: String {
        let week = model.log.filter { $0.date > Date().addingTimeInterval(-7 * 86400) }
        return "\(week.count) asks, \(week.filter(\.granted).count) granted"
    }
}
