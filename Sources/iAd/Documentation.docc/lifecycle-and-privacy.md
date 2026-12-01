# Managing lifecycle and privacy

Keep advertising subordinate to the application's content and scene lifecycle.

## Choose the right ownership scope

Retain one `AdClient` for application-wide configuration and policy. Each actual `UIWindowScene` owns one `SceneAds` context. Each mounted banner owns a separate host session and provider view.

In SwiftUI, `.adHost(client:)` acquires and retains the context for its actual scene. Multiple roots in the same scene share that context; the last owner disposes it. `.adHost(sceneAds)` accepts a caller-owned context, which the caller must dispose when its scene disconnects.

In UIKit, retain the context in a `UIWindowSceneDelegate`, register a controller from its own window, forward activation with `setActive(_:)`, and call `dispose()` on disconnection. The library does not search application-global windows for a presenter.

## Preserve content layout

Banners collapse when no valid creative is available. `.reserve(height:)` provides an explicit alternative. Adaptive width comes from the host's safe area; medium rectangles require at least 300 points of available width.

For a persistent banner next to a native root `TabView`, compose a vertical stack with the tab view and `AdBanner` as siblings. A native tab bar can ignore an ancestor's safe-area inset. Use `.adBanner` on ordinary screen content.

## Prepare before the transition

Call `prepare(_:)` ahead of a natural break. At the break, call `presentIfReady(_:opportunity:from:)`. If no ad is ready, presentation skips immediately without waiting for a network request. A later load completion never automatically presents an ad.

Use one `OpportunityID` for one logical transition. The context remembers the most recent 256 opportunity IDs. A loaded handle is single-use. Default interstitial policy allows at most five presentations per process session and requires a 120-second interval, with application-wide accounting.

Cancellation after provider invocation stops waiting but does not force-dismiss SDK UI or release the presentation lock early. SDK terminal callbacks or a matching scene disconnect finish the real presentation lifecycle. A detached presenting view alone is not evidence that an ad ended.

## Fulfill opt-in rewards

Register a `.rewarded` placement and call `prepare(_:)` before offering the ad. After the user chooses to watch, call `presentRewardedIfReady(_:opportunity:from:onRewardDeliveryFinished:onReward:)` on the same scene context. SwiftUI and UIKit use this same API; UIKit may pass its scene-local presenting controller explicitly.

```swift
@MainActor
func watchRewardedAd(
    scene: SceneAds,
    placement: PlacementID,
    grant: @escaping @MainActor @Sendable (AdRewardReceipt) -> Void
) async -> PresentationOutcome {
    let opportunity = OpportunityID()
    return await scene.presentRewardedIfReady(
        placement,
        opportunity: opportunity,
        onReward: grant
    )
}
```

Grant only from the typed reward callback. A `.dismissed` outcome does not prove that a reward was earned. The callback carries the provider's `AdReward` and the placement, scene, provider, and opportunity identities. The runtime delivers at most one receipt per invoked presentation, including when a provider repeats its earned event.

Cancellation after invocation detaches the outcome waiter while retaining reward fulfillment through the SDK presentation lifetime. Providers may deliver an authoritative reward after dismissal. Use `onRewardDeliveryFinished` to release a recipient reservation when no earned receipt remains possible; a presentation outcome alone does not establish reward finality. Retain the application's reward service independently of the initiating screen, and use the opportunity ID as a stable wallet grant ID. Persistence, retry, recipient selection, and cross-launch deduplication remain application responsibilities; diagnostic events do not replace a durable wallet transaction.

Rewarded and interstitial presentations share presentation exclusion and application-wide frequency accounting. Set an explicit placement policy when user-initiated rewards should use different limits from natural-break interstitials. Only show rewarded ads after explicit user opt-in; never trigger them from preparation or automatic navigation.

## Gate real SDK requests

Provider eligibility starts as unknown. Unknown or blocked eligibility prevents provider initialization and ad requests. Apply provider settings before initialization through typed adapter configuration and the client's `prepareProvider` hook.

Set `.allowed(revision:)` only after your provider-specific privacy flow permits requests. Change the revision when relevant preferences change so pending requests and unpresented caches cannot reuse stale configuration. ATT authorization and ad-request eligibility are separate decisions.

`client.setDisabled(true)` hides banners, cancels pending work, evicts unpresented inventory, and blocks new presentations. Already-invoked SDK full-screen UI keeps its normal terminal lifecycle. Purchase persistence and consent UX belong to the application.

## Pause and resume activity

Use `sceneAds.activity.canResumeActivity` for gameplay, media, or ongoing work. It requires an active scene with no outstanding interruption tokens. The observable state supports SwiftUI reads, and `observe(_:)` supports UIKit callbacks. Pair application-created interruption tokens with `endInterruption(_:)`.

Provider refresh and impression reporting remain distinct from layout. A view becoming visible is not a provider-recorded impression. Failed initial routes dispose their SDK views before a delayed runtime retry; refresh of a mounted creative follows the provider's declared ownership.

## See Also

- <doc:provider-adapters>
- <doc:iad-tutorials>
