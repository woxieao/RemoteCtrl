import SwiftUI
import UIKit

@main
struct DuoRDPApp: App {
    @State private var hostStore = HostStore()
    @State private var activeHost: HostProfile?

    var body: some Scene {
        WindowGroup {
            HostListView(store: hostStore) { host in
                activeHost = host
            }
            .background(
                GameGradeSessionPresenter(
                    activeHost: $activeHost,
                    hostStore: hostStore
                )
            )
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

// MARK: - Game-Grade Full-Screen Presenter (Genuine UIKit System Gesture Deferral)

/// Presents `RemoteSessionView` inside a custom `UIHostingController` that directly overrides
/// `preferredScreenEdgesDeferringSystemGestures = .all` so iOS requires a deliberate double-swipe
/// from any screen edge (including the bottom Home indicator) before exiting the remote desktop.
private struct GameGradeSessionPresenter: UIViewControllerRepresentable {
    @Binding var activeHost: HostProfile?
    let hostStore: HostStore

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let anchor = UIViewController()
        anchor.view.backgroundColor = .clear
        anchor.view.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        let coordinator = context.coordinator

        if let host = activeHost {
            if coordinator.presentedHostID == host.id, coordinator.presentedController != nil {
                return
            }

            let presentBlock: @MainActor () -> Void = {
                guard coordinator.presentedHostID != host.id else { return }
                let sessionView = RemoteSessionView(
                    profile: host,
                    credentials: hostStore.credentials(for: host),
                    onClose: {
                        activeHost = nil
                    }
                )
                let hosting = SessionHostingController(rootView: sessionView)
                hosting.modalPresentationStyle = .fullScreen
                hosting.modalTransitionStyle = .crossDissolve
                hosting.modalPresentationCapturesStatusBarAppearance = true
                coordinator.presentedHostID = host.id
                coordinator.presentedController = hosting
                uiViewController.present(hosting, animated: true) {
                    hosting.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
                    hosting.setNeedsStatusBarAppearanceUpdate()
                }
            }

            if let existing = coordinator.presentedController {
                coordinator.presentedController = nil
                coordinator.presentedHostID = nil
                existing.dismiss(animated: false) {
                    presentBlock()
                }
            } else {
                presentBlock()
            }
        } else if let existing = coordinator.presentedController {
            coordinator.presentedController = nil
            coordinator.presentedHostID = nil
            existing.dismiss(animated: true)
        }
    }

    @MainActor
    final class Coordinator {
        var presentedHostID: UUID?
        weak var presentedController: SessionHostingController?
    }
}

@MainActor
private final class SessionHostingController: UIHostingController<RemoteSessionView> {
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        .all
    }

    override var prefersStatusBarHidden: Bool {
        true
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        false
    }

    override var childForScreenEdgesDeferringSystemGestures: UIViewController? {
        nil
    }

    override var childForHomeIndicatorAutoHidden: UIViewController? {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }
}
