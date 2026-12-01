# Working with providers

Use the fake provider for development and configure real SDKs at the application boundary.

## Exercise predictable states

`FakeAdProvider` makes no network requests. Set its FIFO `bannerResults`, `interstitialResults`, and `rewardedResults` to `.ready()`, `.noFill()`, `.failure(...)`, or `.hang` to exercise loading paths. Loaded fake sessions expose explicit event controls, and disposal removes them from the provider's active registry. Rewarded handles can earn a reward or dismiss without earning one, so tests can distinguish fulfillment from presentation completion.

Inject `ManualAdClock` into both the provider and client to drive delays, expiry, retry, and timeout tests without real sleeps. `AdEventRecorder` can subscribe independently to normalized events. The repository test suites provide working examples.

## Add external providers

Install real providers from their own repositories and register their typed provider instances with the client. SDK-specific setup and consent documentation belongs to those packages:

- [AdMob and optional consent](https://github.com/Prince2k3/iad-admob)
- [Unity Ads](https://github.com/Prince2k3/iad-unityads)

The core package remains SDK-free. Provider eligibility is independent for each registered ID; a decision for one network does not authorize another.

## Implement another adapter

Conform to `AdProvider` and the format-specific `BannerProviding`, `InterstitialProviding`, or `RewardedProviding` protocols. These interfaces live in `AdRuntime`; the runtime does not import concrete adapter packages.

- Keep SDK objects and callbacks on the main actor.
- Declare supported formats, banner refresh ownership, and full-screen concurrency scope.
- Return a retained banner session with its controller before loading, so the host can mount it.
- Report actual creative size, creative-cycle identity, and SDK-owned impression/click events.
- Return expiring, single-use full-screen handles and validate the supplied scene-local presenter.
- Report a reward only when the provider confirms it. Legacy `.rewardEarned` events precede dismissal; providers with later callbacks expose a `ProviderRewardDelivery` channel and finish it only when no more earned callbacks are possible. UI dismissal alone does not end receipt delivery.
- Dispose idempotently and reject obsolete or duplicate callbacks.
- Keep full-screen handles alive until authoritative failure or dismissal, even when the caller cancels.

Prefer a facade around the provider SDK so deterministic tests can script delegate events. Keep vendor imports in the live bridge and use the shared `ProviderRewardedScenario` driver to verify both normal and late callback orders.

## See Also

- <doc:installation>
- <doc:lifecycle-and-privacy>
