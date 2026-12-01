#!/usr/bin/env python3
"""Build isolated repository consumers; never rewrite canonical manifests or publish refs."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def run(args, cwd=None, log=None):
    if log:
        with log.open("w") as output:
            subprocess.run(args, cwd=cwd, stdout=output, stderr=subprocess.STDOUT, check=True)
    else:
        subprocess.run(args, cwd=cwd, check=True, stdout=subprocess.DEVNULL)


def snapshot(source, destination, core_url=None):
    """Copy the current candidate, including uncommitted files but excluding ignored artifacts."""
    files = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=source
    ).decode().split("\0")
    destination.mkdir()
    for relative in sorted(set(filter(None, files))):
        path = source / relative
        if not path.is_file() or relative.startswith(("docs/", ".build/", ".git/")):
            continue
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
    manifest = destination / "Package.swift"
    if core_url:
        text, count = re.subn(
            r'\.package\((?:name:\s*"iAd",\s*)?url:\s*"https://github\.com/Prince2k3/iad(?:\.git)?",\s*(?:revision|from|exact|branch):\s*"[^"]+"\)',
            f'.package(url: "{core_url}", from: "1.0.0")',
            manifest.read_text(),
        )
        if count != 1:
            raise ValueError(f"Expected one canonical core Git dependency in {manifest}")
        manifest.write_text(text)
    run(["git", "init", "--initial-branch=fixture"], cwd=destination)
    run(["git", "add", "."], cwd=destination)
    run(["git", "-c", "user.name=Package Fixture", "-c", "user.email=fixture@localhost",
         "commit", "-m", "Capture package verification candidate"], cwd=destination)
    run(["git", "tag", "1.0.0"], cwd=destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--core", type=Path, required=True)
    parser.add_argument("--admob", type=Path, required=True)
    parser.add_argument("--unity", type=Path, required=True)
    parser.add_argument("--simulator", required=True)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--consumer", choices=["core", "admob", "consent", "unity", "both"])
    args = parser.parse_args()
    output = args.output or Path(tempfile.mkdtemp(prefix="iad-package-graphs-"))
    if args.output:
        output.mkdir(parents=True, exist_ok=False)
    output = output.resolve()
    core, admob, unity = (output / name for name in ("iad", "iad-admob", "iad-unityads"))
    snapshot(args.core.resolve(), core)
    snapshot(args.admob.resolve(), admob, core.as_uri())
    snapshot(args.unity.resolve(), unity, core.as_uri())
    matrix = [
        ("core", [], [], set()),
        ("admob", ["AdMobAdapter"], [], {"swift-package-manager-google-mobile-ads", "swift-package-manager-google-user-messaging-platform"}),
        ("consent", ["AdMobConsent"], [], {"swift-package-manager-google-mobile-ads", "swift-package-manager-google-user-messaging-platform"}),
        ("unity", [], ["UnityAdsAdapter"], {"unity-ads-swift-package"}),
        ("both", ["AdMobAdapter", "AdMobConsent"], ["UnityAdsAdapter"], {"swift-package-manager-google-mobile-ads", "swift-package-manager-google-user-messaging-platform", "unity-ads-swift-package"}),
    ]
    results = []
    for name, google_products, unity_products, expected_vendors in matrix:
        if args.consumer and args.consumer != name:
            continue
        project = output / (name + "-consumer")
        project.mkdir()
        packages = {"iAd": (core, ["iAd"])}
        if google_products:
            packages["iAdAdMob"] = (admob, google_products)
        if unity_products:
            packages["iAdUnityAds"] = (unity, unity_products)
        imports = ["SwiftUI", "iAd", *google_products, *unity_products]
        references = ["AdClient.self", "AdBanner.self", "AdContainerViewController.self", "FakeAdProvider.self"]
        if "AdMobAdapter" in google_products:
            references.append("AdMobProvider.self")
        if "AdMobConsent" in google_products:
            references.append("AdMobConsentController.self")
        if unity_products:
            references.append("UnityAdsProvider.self")
        (project / "App.swift").write_text("\n".join("import " + item for item in imports) + "\n" +
            "@main struct FixtureApp: App { let types: [Any.Type] = [" + ", ".join(references) +
            ']\n var body: some Scene { WindowGroup { Text(String(types.count)) } } }\n')
        if name == "both":
            with (project / "App.swift").open("a") as source:
                source.write('''
@MainActor func makeRegisteredClient() throws -> AdClient {
    let placement = PlacementID("fixture.reward")
    let google = AdMobProvider(configuration: try AdMobConfiguration(adUnitIDs: [placement: "unused"]))
    let unity = UnityAdsProvider(configuration: UnityAdsConfiguration(
        gameID: "unused", adUnitIDs: [placement: "unused"],
        rewardedValues: [placement: AdReward(amount: 1, type: "fixture")], testMode: true,
        privacy: UnityAdsPrivacySettings(targeting: .notApplicable, nonBehavioral: true)))
    return try AdClient(placements: [AdPlacement(id: placement, format: .rewarded,
        route: AdRoute(providerIDs: [google.id, unity.id]))], providers: [google, unity])
}
''')
            (project / "ProviderLinkingTests.swift").write_text('''import Testing
@testable import Consumer
@MainActor @Test func bothProvidersUseTheHostsRuntimeIdentity() throws {
    let client = try makeRegisteredClient()
    #expect(!client.isDisabled)
}
''')
        specification = ["name: PackageConsumer", "packages:"]
        for key, (package, _) in packages.items():
            specification.extend([f"  {key}:", f"    url: {package.as_uri()}", "    exactVersion: 1.0.0"])
        specification.extend([
            "settings:", "  base:", "    SWIFT_VERSION: '6.0'", "    CODE_SIGNING_ALLOWED: NO",
            "    PRODUCT_BUNDLE_IDENTIFIER: dev.iad.fixture.$(PRODUCT_NAME:rfc1034identifier)",
            "    INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES",
            "    INFOPLIST_KEY_UILaunchScreen_Generation: YES",
            "    GENERATE_INFOPLIST_FILE: YES", "targets:", "  Consumer:", "    type: application",
            "    platform: iOS", "    deploymentTarget: '18.0'", "    sources: [App.swift]", "    dependencies:"
        ])
        for key, (_, products) in packages.items():
            specification.extend([f"      - package: {key}", "        products: [" + ", ".join(products) + "]"])
        if "AdMobAdapter" in google_products:
            specification.extend([
                "    info:", "      path: Info.plist", "      properties:",
                "        GADApplicationIdentifier: ca-app-pub-3940256099942544~1458002511"
            ])
        if name == "both":
            specification.extend([
                "  ConsumerTests:", "    type: bundle.unit-test", "    platform: iOS",
                "    deploymentTarget: '18.0'", "    sources: [ProviderLinkingTests.swift]",
                "    dependencies:", "      - target: Consumer", "    settings:", "      base:",
                "        TEST_HOST: $(BUILT_PRODUCTS_DIR)/Consumer.app/Consumer",
                "        BUNDLE_LOADER: $(TEST_HOST)",
                "schemes:", "  Consumer:", "    build:", "      targets:", "        Consumer: all",
                "    test:", "      targets: [ConsumerTests]"
            ])
        (project / "project.yml").write_text("\n".join(specification) + "\n")
        run(["xcodegen", "generate", "--spec", str(project / "project.yml")])
        log = output / (name + ".log")
        derived = output / (name + "-build")
        run(["xcodebuild", "build", "-project", str(project / "PackageConsumer.xcodeproj"),
             "-scheme", "Consumer", "-destination", "platform=iOS Simulator,id=" + args.simulator,
             "-derivedDataPath", str(derived), "SWIFT_EMIT_LOC_STRINGS=NO"], log=log)
        state = json.loads((derived / "SourcePackages/workspace-state.json").read_text())
        identities = {item["packageRef"]["identity"] for item in state["object"]["dependencies"]}
        known_vendors = {"swift-package-manager-google-mobile-ads", "swift-package-manager-google-user-messaging-platform", "unity-ads-swift-package"}
        actual_vendors = identities & known_vendors
        if actual_vendors != expected_vendors:
            raise AssertionError(f"{name}: vendor graph {actual_vendors}, expected {expected_vendors}")
        if "iad" not in identities:
            raise AssertionError(f"{name}: missing canonical iAd identity")
        build_text = log.read_text()
        if name == "consent" and re.search(r"in target 'AdMobAdapter'", build_text):
            raise AssertionError("Consent-only consumer built the advertising adapter")
        if name == "both":
            run(["xcodebuild", "test", "-project", str(project / "PackageConsumer.xcodeproj"),
                 "-scheme", "Consumer", "-destination", "platform=iOS Simulator,id=" + args.simulator,
                 "-derivedDataPath", str(derived), "-resultBundlePath", str(output / "linking.xcresult"),
                 "-collect-test-diagnostics", "never", "SWIFT_EMIT_LOC_STRINGS=NO"], log=output / "linking.log")
        results.append({"consumer": name, "identities": sorted(identities), "build": "passed"})
        print(name + ": passed", flush=True)
    (output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    print("Evidence: " + str(output), flush=True)


if __name__ == "__main__":
    main()
