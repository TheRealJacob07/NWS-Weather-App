import Foundation
import WatchConnectivity

/// Pushes the latest forecast snapshot to the paired Apple Watch so the
/// Watch app opens instantly on the same location the phone is showing.
/// The Watch still refreshes on its own; this just keeps the two in step.
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    private var pending: Data?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ snapshot: WidgetSnapshot) {
        guard WCSession.isSupported(), let data = SnapshotStore.encode(snapshot) else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pending = data
            return
        }
        push(data, via: session)
    }

    private func push(_ data: Data, via session: WCSession) {
        guard session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(["snapshot": data])
        // Complications get a small daily budget of immediate transfers.
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 {
            session.transferCurrentComplicationUserInfo(["snapshot": data])
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            if let data = self.pending {
                self.pending = nil
                self.push(data, via: session)
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
