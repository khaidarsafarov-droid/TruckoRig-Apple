import ObjectiveC
import SwiftUI
import UIKit

/// Push and pop stay on one animation.
///
/// SwiftUI shows or hides the navigation bar with its own animation while the
/// screen is sliding. That second animation pauses the slide about halfway,
/// then lets it finish. While a transition is already running, the bar change
/// is applied without starting another animation. The slide keeps moving.
enum NavigationTransition {
    private typealias SetHidden = @convention(c) (UINavigationController, Selector, Bool, Bool) -> Void
    private static var originalSetHidden: SetHidden?

    /// Replaces `setNavigationBarHidden` once. A Swift method exchange would call itself
    /// (static dispatch) and overflow the stack, so the original IMP is invoked directly.
    static let install: Void = {
        let selector = #selector(UINavigationController.setNavigationBarHidden(_:animated:))
        guard let method = class_getInstanceMethod(UINavigationController.self, selector) else { return }
        originalSetHidden = unsafeBitCast(method_getImplementation(method), to: SetHidden.self)
        let block: @convention(block) (UINavigationController, Bool, Bool) -> Void = { nav, hidden, animated in
            let inTransition = nav.transitionCoordinator != nil
            let apply = {
                originalSetHidden?(nav, selector, hidden, inTransition ? false : animated)
                return ()
            }
            if inTransition {
                UIView.performWithoutAnimation(apply)
            } else {
                apply()
            }
            StackPopGesture.attach(to: nav)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }()
}

/// Keeps the edge-swipe back gesture after the navigation bar is hidden.
///
/// The system turns the gesture off when the bar is hidden. A delegate that
/// lives on the disappearing screen also stalls the pop: the transition asks
/// that delegate while the screen is already leaving. This delegate stays
/// with the navigation controller.
enum StackPopGesture {
    private static var key: UInt8 = 0

    static func attach(to navigationController: UINavigationController) {
        guard let recognizer = navigationController.interactivePopGestureRecognizer else { return }
        if recognizer.delegate is Delegate { return }
        let delegate = Delegate(navigationController: navigationController)
        objc_setAssociatedObject(
            navigationController,
            &key,
            delegate,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        recognizer.delegate = delegate
    }

    final class Delegate: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        init(navigationController: UINavigationController) {
            self.navigationController = navigationController
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            // A second gesture during a slide is what leaves the previous screen stuck mid-way.
            guard navigationController.transitionCoordinator == nil else { return false }
            return navigationController.viewControllers.count > 1
        }
    }
}

/// Runs work after the push or pop has finished, not in `onAppear` / `onDisappear`.
///
/// Those callbacks fire while the slide is still moving. A `withAnimation` or a
/// journal reload there pauses the screen in the middle of the transition.
struct AfterNavigationTransition: UIViewControllerRepresentable {
    var onDidAppear: () -> Void
    var onDidDisappear: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(onDidAppear: onDidAppear, onDidDisappear: onDidDisappear)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onDidAppear = onDidAppear
        controller.onDidDisappear = onDidDisappear
    }

    final class Controller: UIViewController {
        var onDidAppear: () -> Void
        var onDidDisappear: () -> Void

        init(onDidAppear: @escaping () -> Void, onDidDisappear: @escaping () -> Void) {
            self.onDidAppear = onDidAppear
            self.onDidDisappear = onDidDisappear
            super.init(nibName: nil, bundle: nil)
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onDidAppear()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            onDidDisappear()
        }
    }
}
