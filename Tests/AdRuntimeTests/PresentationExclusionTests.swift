import Foundation
import Testing
import AdCore
@testable import AdRuntime

@Suite(.serialized) @MainActor
struct PresentationExclusionTests {
    @Test func exclusionSharesSDKLeaseAndRequiresExplicitIdempotentCancellation() throws {
        let client = try AdClient(placements: [], providers: [])
        let sdkLease = try #require(client.acquireFullScreenLease())
        #expect(client.beginPresentationExclusion() == nil)
        client.releaseFullScreenLease(sdkLease)
        let scope = try #require(client.beginPresentationExclusion())
        #expect(client.acquireFullScreenLease() == nil)
        #expect(client.beginPresentationExclusion() == nil)
        scope.cancel(); scope.cancel()
        let next = try #require(client.acquireFullScreenLease())
        scope.cancel()
        #expect(client.acquireFullScreenLease() == nil)
        client.releaseFullScreenLease(next)
    }

    @Test func exclusionInterruptsLiveAndNewContextsWithIndependentSameIDTokens() throws {
        let client = try AdClient(placements: [], providers: [])
        let id = SceneID()
        let original = client.makeScene(id: id)
        original.setActive(true)
        let disposed = client.makeScene(); disposed.dispose()
        let scope = try #require(client.beginPresentationExclusion())
        #expect(original.activity.isInterrupted)
        #expect(!original.activity.canResumeActivity)
        #expect(!disposed.activity.isInterrupted)
        original.dispose()
        let replacement = client.makeScene(id: id)
        replacement.setActive(true)
        #expect(replacement !== original)
        #expect(replacement.activity.isInterrupted)
        #expect(client.makeScene(id: id) === replacement)
        let independent = replacement.activity.beginInterruption()
        scope.cancel()
        #expect(!original.activity.isInterrupted)
        #expect(replacement.activity.isInterrupted)
        replacement.activity.endInterruption(independent)
        #expect(replacement.activity.canResumeActivity)
        replacement.dispose()
    }

    @Test func leaseIsOwnedBeforeBeginObserversCreateAnotherScene() throws {
        let client = try AdClient(placements: [], providers: [])
        let first = client.makeScene()
        var created: SceneAds?
        let observation = first.activity.observe {
            guard first.activity.isInterrupted, created == nil else { return }
            #expect(client.acquireFullScreenLease() == nil)
            #expect(client.beginPresentationExclusion() == nil)
            created = client.makeScene()
            #expect(created?.activity.isInterrupted == true)
        }
        defer { observation.cancel(); first.dispose(); created?.dispose() }
        let scope = try #require(client.beginPresentationExclusion())
        #expect(created != nil)
        scope.cancel()
        #expect(!first.activity.isInterrupted)
        #expect(created?.activity.isInterrupted == false)
    }

    @Test func endingObserverCanAcquireSDKLeaseWithoutOldCleanupReleasingIt() throws {
        let client = try AdClient(placements: [], providers: [])
        let first = client.makeScene()
        let second = client.makeScene()
        let scope = try #require(client.beginPresentationExclusion())
        var newLease: UUID?
        let observation = first.activity.observe {
            if !first.activity.isInterrupted { newLease = client.acquireFullScreenLease() }
        }
        defer { observation.cancel(); first.dispose(); second.dispose() }
        scope.cancel(); scope.cancel()
        #expect(!first.activity.isInterrupted)
        #expect(!second.activity.isInterrupted)
        #expect(newLease != nil)
        #expect(client.acquireFullScreenLease() == nil)
        if let newLease { client.releaseFullScreenLease(newLease) }
    }

    @Test func endingObserverCanBeginNewScopeWithoutLosingItsActivityTokens() throws {
        let client = try AdClient(placements: [], providers: [])
        let first = client.makeScene()
        let second = client.makeScene()
        let scope = try #require(client.beginPresentationExclusion())
        var newScope: AdSubscription?
        let observation = first.activity.observe {
            if !first.activity.isInterrupted, newScope == nil { newScope = client.beginPresentationExclusion() }
        }
        scope.cancel()
        observation.cancel()
        #expect(newScope != nil)
        #expect(first.activity.isInterrupted)
        #expect(second.activity.isInterrupted)
        #expect(client.acquireFullScreenLease() == nil)
        newScope?.cancel()
        #expect(!first.activity.isInterrupted)
        #expect(!second.activity.isInterrupted)
        first.dispose(); second.dispose()
    }

    @Test func exclusionOwnsActivitiesWithoutRetainingScenesClientOrUI() throws {
        var client: AdClient? = try AdClient(placements: [], providers: [])
        weak var weakClient = client
        var scene: SceneAds? = client?.makeScene()
        weak var weakScene = scene
        weak var weakActivity = scene?.activity
        let scope = try #require(client?.beginPresentationExclusion())
        scene?.dispose(); scene = nil
        #expect(weakScene == nil)
        #expect(weakActivity != nil)
        client = nil
        #expect(weakClient == nil)
        #expect(weakActivity == nil)
        scope.cancel()
    }
}
