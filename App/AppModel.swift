import Foundation
import NetworkExtension
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var filterOn = false
    @Published var status = ""
    @Published var passes: [Pass] = []
    @Published var log: [PassRequest] = []
    @Published var gateSite: String = "Instagram"
    @Published var pendingGate = false

    private var timer: Timer?
    private var lastSeenBlock = Date()
    let judge = IntentJudge()

    init() {
        refresh()
        loadFilterState()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func tick() {
        refresh()
        if let b = PassStore.lastBlocked(), b.at > lastSeenBlock {
            lastSeenBlock = b.at
            gateSite = b.site
            pendingGate = true
        }
    }

    func refresh() {
        passes = PassStore.passes().filter { $0.isActive }
        log = PassStore.log()
    }

    func loadFilterState() {
        NEFilterManager.shared().loadFromPreferences { [weak self] err in
            Task { @MainActor in
                self?.filterOn = NEFilterManager.shared().isEnabled
                if let err { self?.status = err.localizedDescription }
            }
        }
    }

    func setFilter(_ on: Bool) {
        let m = NEFilterManager.shared()
        m.loadFromPreferences { [weak self] _ in
            if m.providerConfiguration == nil {
                let c = NEFilterProviderConfiguration()
                c.filterSockets = true
                c.filterBrowsers = false
                m.providerConfiguration = c
            }
            m.localizedDescription = "Hustle Blocker"
            m.isEnabled = on
            m.saveToPreferences { err in
                Task { @MainActor in
                    self?.filterOn = m.isEnabled
                    self?.status = err?.localizedDescription ?? (on ? "Blocking is on." : "Blocking is off.")
                }
            }
        }
    }

    func ask(intent: String, site: String) async -> Verdict {
        let v = await judge.judge(intent: intent, site: site, recent: Array(log.prefix(10)))
        PassStore.append(PassRequest(site: site, intent: intent, date: Date(), granted: v.granted, minutes: v.minutes, reason: v.reason))
        if v.granted { PassStore.grant(site: site, intent: intent, minutes: v.minutes) }
        refresh()
        return v
    }
}
