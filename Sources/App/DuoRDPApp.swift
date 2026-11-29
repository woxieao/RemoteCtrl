import SwiftUI

@main
struct DuoRDPApp: App {
    @State private var hostStore = HostStore()
    @State private var activeHost: HostProfile?

    var body: some Scene {
        WindowGroup {
            HostListView(store: hostStore) { host in
                activeHost = host
            }
            .fullScreenCover(item: $activeHost) { host in
                RemoteSessionView(
                    profile: host,
                    credentials: hostStore.credentials(for: host),
                    onClose: {
                        activeHost = nil
                    }
                )
            }
            .onOpenURL { url in
                // Triggered when tapping the Dynamic Island or Lock Screen Live Activity (`duordp://resume`).
                // If an active session is already presented, iOS brings it straight to foreground.
                guard url.scheme?.lowercased() == "duordp" else { return }
                if activeHost == nil, let first = hostStore.hosts.first {
                    activeHost = first
                }
            }
        }
    }
}
