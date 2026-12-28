import Combine
import CoreTelephony
import Foundation
import Network
import UIKit

@MainActor
final class NetworkAccessMonitor: ObservableObject {
    @Published private(set) var isSatisfied = false
    @Published private(set) var accessEpoch = 0

    private let pathMonitor = NWPathMonitor()
    private let cellularData = CTCellularData()
    private let pathQueue = DispatchQueue(label: "hm.network.path")
    private var started = false
    private var lastSignal = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    func start(onReady: @escaping @MainActor () -> Void) {
        guard !started else { return }
        started = true

        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let satisfied = path.status == .satisfied
                let becameReady = satisfied && !self.isSatisfied
                self.isSatisfied = satisfied
                if becameReady {
                    self.signalReady(onReady)
                }
            }
        }
        pathMonitor.start(queue: pathQueue)

        cellularData.cellularDataRestrictionDidUpdateNotifier = { [weak self] state in
            Task { @MainActor in
                guard state == .notRestricted else { return }
                self?.signalReady(onReady)
            }
        }

        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.signalReady(onReady)
            }
        })
    }

    func signalReady(_ onReady: @escaping @MainActor () -> Void) {
        let now = Date()
        guard now.timeIntervalSince(lastSignal) > 0.6 else { return }
        lastSignal = now
        accessEpoch += 1
        onReady()
    }
}
