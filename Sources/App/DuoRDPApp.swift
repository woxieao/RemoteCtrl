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
        }
    }
}
