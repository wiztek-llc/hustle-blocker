import Foundation
import NetworkExtension
import SystemExtensions

/// Installs the filter system extension, turns the content filter on and off, and syncs it over XPC.
@MainActor
final class FilterController: NSObject, OSSystemExtensionRequestDelegate {
    static let shared = FilterController()
    var onStatus: ((String) -> Void)?
    private var pendingEnable = false
    private var connection: NSXPCConnection?

    /// Step 1: ask macOS to install (or update) the system extension. The user approves it once in System Settings.
    func activate(thenEnable: Bool) {
        pendingEnable = thenEnable
        let r = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: FilterIDs.extensionBundleID, queue: .main)
        r.delegate = self
        OSSystemExtensionManager.shared.submitRequest(r)
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                             withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }

    nonisolated func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        Task { @MainActor in onStatus?("Approve Hustle Blocker in System Settings › General › Login Items & Extensions › Network Extensions.") }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        Task { @MainActor in
            if pendingEnable { setEnabled(true) { _ in } }
            onStatus?(result == .willCompleteAfterReboot ? "Restart your Mac to finish installing the filter." : "Filter installed.")
        }
    }

    nonisolated func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        Task { @MainActor in onStatus?("Couldn't install the filter: \(error.localizedDescription)") }
    }

    /// Step 2: the content filter configuration.
    func setEnabled(_ on: Bool, done: @escaping (Bool) -> Void) {
        let m = NEFilterManager.shared()
        m.loadFromPreferences { [weak self] _ in
            if m.providerConfiguration == nil {
                let c = NEFilterProviderConfiguration()
                c.filterSockets = true
                c.filterPackets = false
                c.filterDataProviderBundleIdentifier = FilterIDs.extensionBundleID
                m.providerConfiguration = c
            }
            m.localizedDescription = "Hustle Blocker"
            m.isEnabled = on
            m.saveToPreferences { err in
                Task { @MainActor in
                    if let err { self?.onStatus?(err.localizedDescription) }
                    else { self?.onStatus?(on ? "Blocking is on." : "Blocking is off.") }
                    done(m.isEnabled)
                }
            }
        }
    }

    func isEnabled(_ done: @escaping (Bool) -> Void) {
        NEFilterManager.shared().loadFromPreferences { _ in
            let on = NEFilterManager.shared().isEnabled
            Task { @MainActor in done(on) }
        }
    }

    /// Sends the config, gets back what the filter blocked last.
    func sync(_ config: FilterConfig, reply: @escaping (FilterReport?) -> Void) {
        guard let data = try? JSONEncoder().encode(config) else { return reply(nil) }
        let c = connection ?? {
            let c = NSXPCConnection(machServiceName: FilterIDs.machService, options: [])
            c.remoteObjectInterface = NSXPCInterface(with: FilterXPC.self)
            c.invalidationHandler = { Task { @MainActor in FilterController.shared.connection = nil } }
            c.interruptionHandler = { Task { @MainActor in FilterController.shared.connection = nil } }
            c.resume()
            connection = c
            return c
        }()
        let proxy = c.remoteObjectProxyWithErrorHandler { _ in Task { @MainActor in reply(nil) } } as? FilterXPC
        proxy?.sync(data) { d in
            let r = try? JSONDecoder().decode(FilterReport.self, from: d)
            Task { @MainActor in reply(r) }
        }
    }
}
