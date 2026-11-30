import UIKit
import AdCore
import AdRuntime

@MainActor
final class ExampleContentController: UIViewController {
    private let ads: SceneAds
    private let status = UILabel()
    private var item = 1

    init(ads: SceneAds) {
        self.ads = ads
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(ads:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Item 1"
        status.numberOfLines = 0

        let prepare = UIButton(type: .system)
        prepare.setTitle("Prepare ad", for: .normal)
        prepare.addTarget(self, action: #selector(prepareInterstitial), for: .touchUpInside)
        let complete = UIButton(type: .system)
        complete.setTitle("Complete item", for: .normal)
        complete.addTarget(self, action: #selector(completeItem), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [status, prepare, complete])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20)
        ])
    }

    @objc private func prepareInterstitial() {
        Task { status.text = await ads.prepare(Placements.completed) ? "Ad ready" : "No ad available" }
    }

    @objc private func completeItem() {
        Task {
            let result = await ads.presentIfReady(
                Placements.completed, opportunity: OpportunityID(), from: self
            )
            item += 1
            status.text = "Item \(item): \(result)"
        }
    }
}
