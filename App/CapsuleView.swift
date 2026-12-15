import SwiftUI

struct CapsuleView: View {
    @EnvironmentObject var model: AppModel
    @State private var days = 90
    @State private var confirm = false
    @State private var working = false
    @State private var message = ""
    @State private var revealed: String?

    var body: some View {
        Section("Time capsule lock (strongest)") {
            if let s = TimeCapsule.stored {
                Text("Sealed until \(s.unlock.formatted(date: .abbreviated, time: .shortened)). The profile's removal password is inside, and nobody can open it before then.")
                Button("Open the capsule") { Task { await open(s) } }
                    .disabled(working || s.unlock > Date())
                if let p = revealed {
                    Text("Removal password:").font(.caption)
                    Text(p).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    Text("Use it in System Settings › General › Device Management to remove Hustle Blocker Lock.").font(.caption)
                }
            } else {
                Text("Installs a profile that keeps blocking on. Its removal password is random, sealed in a time capsule that opens on the date you pick, and then forgotten.")
                    .font(.caption).foregroundStyle(.secondary)
                Stepper("Seal for \(days) days", value: $days, in: 7...365, step: 7)
                Button(working ? "Sealing…" : "Seal and install") { confirm = true }.disabled(working)
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .alert("Seal for \(days) days?", isPresented: $confirm) {
            Button("Seal it", role: .destructive) { Task { await seal() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Until \(Date().addingTimeInterval(Double(days) * 86400).formatted(date: .abbreviated, time: .omitted)) the only way to remove blocking is wiping this Mac. There is no recovery.")
        }
    }

    private func seal() async {
        working = true; defer { working = false }
        do {
            _ = try await LockProfile.createAndInstall(days: days)
            message = "Sealed. Finish installing \"Hustle Blocker Lock\" in System Settings › General › Device Management."
            model.refresh()
        } catch { message = error.localizedDescription }
    }

    private func open(_ s: TimeCapsule.Sealed) async {
        working = true; defer { working = false }
        do { revealed = try await TimeCapsule.shared.open(s) }
        catch { message = error.localizedDescription }
    }
}
