import UIKit
import AdCore
import AdRuntime
import AdUIKit

@MainActor final class DemoController: UIViewController {
    let ads: SceneAds
    var reloadBanners: (() -> Void)?
    private let status = UILabel()
    private let ticks = UILabel()
    private let results = UISegmentedControl(items: ["Ready", "No fill", "Failure"])
    private var level = 1
    private var count = 0
    private var tickTask: Task<Void, Never>?
    private var subscription: AdSubscription?
    init(ads: SceneAds) { self.ads = ads; super.init(nibName: nil, bundle: nil) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        let title = UILabel(); title.text = "iAd Demo"; title.font = .preferredFont(forTextStyle: .largeTitle)
        status.numberOfLines = 0; status.text = "Level 1 • Ready to play"; status.accessibilityIdentifier = "demo.outcome"
        results.selectedSegmentIndex = 0
        let remove = UISwitch(); remove.accessibilityIdentifier = "demo.removeAds"
        remove.addTarget(self, action: #selector(removeAds(_:)), for: .valueChanged)
        let removeLabel = UILabel(); removeLabel.text = "Remove ads"
        let removal = UIStackView(arrangedSubviews: [removeLabel, remove]); removal.distribution = .equalSpacing
        let stack = UIStackView(arrangedSubviews: [title, status, ticks, button("Prepare Ad", "demo.prepare", #selector(prepareInterstitialTapped)), button("Next Level", "demo.next", #selector(nextLevelTapped)), results, button("Apply and reload", "demo.reload", #selector(reload)), removal])
        stack.axis = .vertical; stack.spacing = 24; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24), stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24), stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24)])
        subscription = ads.activity.observe { [weak self] in self?.updateTicks() }
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if self.ads.activity.canResumeActivity { self.count += 1 }
                self.updateTicks()
            }
        }
        updateTicks()
    }
    private func button(_ title: String, _ id: String, _ selector: Selector) -> UIButton {
        let button = UIButton(type: .system); button.setTitle(title, for: .normal); button.accessibilityIdentifier = id
        button.addTarget(self, action: selector, for: .touchUpInside); return button
    }
    private func updateTicks() { ticks.text = "Active ticks: \(count) • \(ads.activity.canResumeActivity ? "running" : "paused")" }
    @objc private func prepareInterstitialTapped() { Task { status.text = await ads.prepare(DemoConfiguration.completed) ? "Ad prepared" : "Ad unavailable" } }
    @objc private func nextLevelTapped() {
        Task { let outcome = await ads.presentIfReady(DemoConfiguration.completed, opportunity: OpportunityID()); level += 1; status.text = "Level \(level) • \(outcome)" }
    }
    @objc private func reload() { DemoConfiguration.shared.script(results.selectedSegmentIndex); ads.evictUnpresentedInventory(); reloadBanners?() }
    @objc private func removeAds(_ sender: UISwitch) { DemoConfiguration.shared.client.setDisabled(sender.isOn) }
    deinit { tickTask?.cancel(); let subscription = subscription; Task { @MainActor in subscription?.cancel() } }
}

@MainActor final class ArticleController: UIViewController {
    private let sponsor: AdBannerViewController
    init(ads: SceneAds) { sponsor = AdBannerViewController(placement: DemoConfiguration.sponsor, ads: ads); super.init(nibName: nil, bundle: nil) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    func reload() { sponsor.reload() }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .systemBackground
        let scroll = UIScrollView(); scroll.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(scroll)
        let title = UILabel(); title.text = "An article with a sponsor"; title.font = .preferredFont(forTextStyle: .title1); title.numberOfLines = 0
        let text = UILabel(); text.text = "Article content continues below the sponsor."; text.numberOfLines = 0
        addChild(sponsor)
        let stack = UIStackView(arrangedSubviews: [title, sponsor.view, text]); stack.axis = .vertical; stack.spacing = 24; stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack); sponsor.didMove(toParent: self)
        let height = sponsor.view.heightAnchor.constraint(equalToConstant: sponsor.occupiedHeight); height.isActive = true
        sponsor.onHeightChange = { [weak self] value in height.constant = value; self?.view.setNeedsLayout() }
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor), scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16), stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16), stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24), stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24), stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }
}
