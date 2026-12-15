import Foundation
import NetworkExtension
import SwiftUI
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published var filterOn = false
    @Published var status = ""
    @Published var passes: [Pass] = []
    @Published var log: [PassRequest] = []
    @Published var gateSite: String = "Instagram"
    @Published var pendingGate = false
    @Published var customSites: [String] = Settings.customSites
    @Published var lockUntil: Date? = Settings.lockUntil
    private var lastGuardCheck = Date.distantPast

    private var timer: Timer?
    private var lastSeenBlock = Date()
    let judge = IntentJudge()

    init() {
        refresh()
        loadFilterState()
        try? SMAppService.mainApp.register()   // start at login
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func tick() {
        refresh()
        // Guard: while locked, switch the filter straight back on if anything turned it off.
        if Settings.isLocked, Date().timeIntervalSince(lastGuardCheck) > 5 {
            lastGuardCheck = Date()
            NEFilterManager.shared().loadFromPreferences { [weak self] _ in
                if !NEFilterManager.shared().isEnabled { Task { @MainActor in self?.setFilter(true) } }
            }
        }
        if let b = PassStore.lastBlocked(), b.at > lastSeenBlock {
            lastSeenBlock = b.at
            gateSite = b.site
            pendingGate = true
        }
    }

    func refresh() {
        passes = PassStore.passes().filter { $0.isActive }
        log = PassStore.log()
        customSites = Settings.customSites
        lockUntil = Settings.lockUntil
    }

    var isLocked: Bool { Settings.isLocked }

    func lock(days: Int) {
        Settings.lock(days: days)
        setFilter(true)
        refresh()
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
        if !on && Settings.isLocked {
            status = "Locked until \(Settings.lockUntil!.formatted(date: .abbreviated, time: .shortened))."
            filterOn = true
            return
        }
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
