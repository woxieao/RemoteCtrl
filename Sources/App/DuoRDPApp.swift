import SwiftUI
import UIKit

@MainActor
final class DuoRDPAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        SessionLiveActivityManager.cleanupOrphanedActivities()
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        SessionLiveActivityManager.endAllActivitiesSynchronously()
    }
}

@main
struct DuoRDPApp: App {
    @UIApplicationDelegateAdaptor(DuoRDPAppDelegate.self) private var appDelegate
    @State private var hostStore = HostStore()
    @State private var langStore = AppLanguageStore.shared
    @State private var activeHost: HostProfile?

    var body: some Scene {
        WindowGroup {
            HostListView(store: hostStore) { host in
                activeHost = host
            }
            .environment(\.locale, langStore.effectiveLocale)
            .background(
                GameGradeSessionPresenter(
                    activeHost: $activeHost,
                    hostStore: hostStore
                )
            )
            .onOpenURL { url in
                // Triggered when tapping the Dynamic Island or Lock Screen Live Activity (`decktop://resume` or legacy `duordp://resume`).
                // If an active session is already presented, iOS brings it straight to foreground.
                let scheme = url.scheme?.lowercased()
                guard scheme == "decktop" || scheme == "duordp" else { return }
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
                        coordinator.dismissPresented(animated: true)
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
        } else {
            coordinator.dismissPresented(animated: true)
        }
    }

    @MainActor
    final class Coordinator {
        var presentedHostID: UUID?
        weak var presentedController: SessionHostingController?

        func dismissPresented(animated: Bool) {
            let controller = presentedController
            presentedController = nil
            presentedHostID = nil

            guard let controller else { return }

            let performDismiss: @MainActor @Sendable () -> Void = {
                guard let presenter = controller.presentingViewController else { return }
                presenter.dismiss(animated: animated)
            }

            if controller.isBeingPresented, let transition = controller.transitionCoordinator {
                transition.animate(alongsideTransition: nil) { _ in
                    Task { @MainActor in
                        performDismiss()
                    }
                }
            } else {
                performDismiss()
            }
        }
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
