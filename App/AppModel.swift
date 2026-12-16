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
    @Published var adultDomains = 0
    @Published var safeSearchOn = false
    @Published var customSites: [String] = Settings.customSites
    @Published var enabledSites: [String] = Settings.enabledSites
    @Published var lockUntil: Date? = Settings.lockUntil
    private var lastGuardCheck = Date.distantPast

    private var timer: Timer?
    private var lastSeenBlock = Date()
    let judge = IntentJudge()
    let bouncer = Bouncer()
    var pageCache: [String: (check: PageCheck, date: Date)] = [:]
    private var server: GateServer?
    @Published var extensionAlive = false

    init() {
        refresh()
        loadFilterState()
        try? SMAppService.mainApp.register()   // start at login
        lastSeenBlock = Date()
        let server = GateServer { [weak self] req in
            guard let self else { return .text("gone", status: 500) }
            return await self.route(req)
        }
        server.start()
        self.server = server
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func tick() {
        refresh()
        // Guard: while locked, switch the filter straight back on if anything turned it off.
        if Settings.isLocked, Date().timeIntervalSince(lastGuardCheck) > 5 {
            lastGuardCheck = Date()
            FilterController.shared.isEnabled { [weak self] on in
                self?.filterOn = on
                if !on { FilterController.shared.setEnabled(true) { self?.filterOn = $0 } }
            }
            SafeDNS.isEnabled { [weak self] on in
                self?.safeSearchOn = on
                if !on { SafeDNS.setEnabled(true) { ok, _ in self?.safeSearchOn = ok } }
            }
        }
        extensionAlive = GateStore.alive
        let config = FilterConfig(customSites: Settings.customSites, enabledSites: Settings.enabledSites, passes: passes,
                                  extensionSeen: GateStore.lastSeen, requireExtension: GateStore.ever)
        FilterController.shared.sync(config) { [weak self] r in
            guard let self, let r, let site = r.lastBlockedSite, let at = r.lastBlockedAt else { return }
            self.adultDomains = r.adultDomains
            if at > self.lastSeenBlock, PassStore.activePass(for: site) == nil, !GateStore.alive {
                self.lastSeenBlock = at
                self.gateSite = site
                self.pendingGate = true
            }
        }
    }

    func refresh() {
        passes = PassStore.passes().filter { $0.isActive }
        log = PassStore.log()
        customSites = Settings.customSites
        enabledSites = Settings.enabledSites
        lockUntil = Settings.lockUntil
    }

    var isLocked: Bool { Settings.isLocked }

    func lock(days: Int) {
        Settings.lock(days: days)
        setFilter(true)
        refresh()
    }

    func loadFilterState() {
        FilterController.shared.onStatus = { [weak self] in self?.status = $0 }
        FilterController.shared.isEnabled { [weak self] in self?.filterOn = $0 }
        SafeDNS.isEnabled { [weak self] in self?.safeSearchOn = $0 }
        // Install or update the system extension on every launch; it's a no-op once current.
        FilterController.shared.activate(thenEnable: Settings.isLocked)
    }

    func setFilter(_ on: Bool) {
        if !on && Settings.isLocked {
            status = "Locked until \(Settings.lockUntil!.formatted(date: .abbreviated, time: .shortened))."
            filterOn = true
            return
        }
        if on {
            FilterController.shared.activate(thenEnable: true)
            SafeDNS.setEnabled(true) { [weak self] ok, err in
                self?.safeSearchOn = ok
                if let err { self?.status = "SafeSearch: \(err)" }
            }
        } else {
            FilterController.shared.setEnabled(false) { [weak self] in self?.filterOn = $0 }
            SafeDNS.setEnabled(false) { [weak self] ok, _ in self?.safeSearchOn = ok }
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
