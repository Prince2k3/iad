import UIKit

/// A weak presentation anchor tied to one window scene; never searches global application windows.
@MainActor
public final class PresentationAnchor {
    public private(set) weak var windowScene: UIWindowScene?
    public private(set) weak var controller: UIViewController?

    public init() {}

    @discardableResult public func register(_ controller: UIViewController) -> Bool {
        guard let scene = controller.viewIfLoaded?.window?.windowScene else { return false }
        if let existing = windowScene, existing !== scene { return false }
        windowScene = scene
        self.controller = controller
        return true
    }

    public func clear(ifMatching controller: UIViewController) {
        if self.controller === controller { self.controller = nil }
    }

    func presenter(explicit: UIViewController?) -> UIViewController? {
        guard let scene = windowScene,
              scene.activationState == .foregroundActive,
              let candidate = explicit ?? controller,
              candidate.viewIfLoaded?.window?.windowScene === scene else { return nil }
        var root = candidate
        if explicit == nil {
            while let parent = root.parent { root = parent }
        }
        guard root.presentedViewController == nil, !root.isBeingDismissed, !root.isBeingPresented,
              root.transitionCoordinator == nil, root.viewIfLoaded?.window != nil else { return nil }
        return root
    }
}
