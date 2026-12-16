import SwiftUI

struct GateView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var intent = ""
    @State private var verdict: Verdict?
    @State private var thinking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(model.gateSite) is locked").font(.title2.bold())
            Text("What are you here for? Be specific.").foregroundStyle(.secondary)
            Picker("Site", selection: $model.gateSite) {
                ForEach(SharedConfig.allSites(enabled: Settings.enabledSites, custom: Settings.customSites), id: \.self) { Text($0) }
            }
            TextField("e.g. Reply to Mia's DM about Saturday", text: $intent, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            if let v = verdict {
                Text(v.reason).foregroundStyle(v.granted ? .green : .red)
            }
            HStack {
                Button("Never mind") { dismissWindow(id: "gate") }
                Spacer()
                Button(thinking ? "Thinking…" : "Ask for a pass", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(intent.trimmingCharacters(in: .whitespaces).isEmpty || thinking)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func submit() {
        guard !thinking else { return }
        thinking = true
        Task {
            let v = await model.ask(intent: intent, site: model.gateSite)
            verdict = v
            thinking = false
            if v.granted {
                try? await Task.sleep(for: .seconds(1.2))
                intent = ""; verdict = nil
                dismissWindow(id: "gate")
            }
        }
    }
}
