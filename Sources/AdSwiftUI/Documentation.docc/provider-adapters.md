# Working with providers

Use the fake provider for development and configure real SDKs at the application boundary.

## Exercise predictable states

`FakeAdProvider` makes no network requests. Set its FIFO `bannerResults`, `interstitialResults`, and `rewardedResults` to `.ready()`, `.noFill()`, `.failure(...)`, or `.hang` to exercise loading paths. Loaded fake sessions expose explicit event controls, and disposal removes them from the provider's active registry. Rewarded handles can earn a reward or dismiss without earning one, so tests can distinguish fulfillment from presentation completion.

Inject `ManualAdClock` into both the provider and client to drive delays, expiry, retry, and timeout tests without real sleeps. `AdEventRecorder` can subscribe independently to normalized events. The repository test suites provide working examples.

## Implement another adapter

Conform to `AdProvider` and the format-specific `BannerProviding`, `InterstitialProviding`, or `RewardedProviding` protocols. These interfaces live in `AdRuntime`; the runtime does not import concrete adapter packages.

- Keep SDK objects and callbacks on the main actor.
- Declare supported formats, banner refresh ownership, and full-screen concurrency scope.
- Return a retained banner session with its controller before loading, so the host can mount it.
- Report actual creative size, creative-cycle identity, and SDK-owned impression/click events.
- Return expiring, single-use full-screen handles and validate the supplied scene-local presenter.
- Report `.rewardEarned` only when the provider confirms a reward. Dismissal alone does not earn one. Deliver the earned event before the terminal dismissal event; callbacks after termination are ignored.
- Dispose idempotently and reject obsolete or duplicate callbacks.
- Keep full-screen handles alive until authoritative failure or dismissal, even when the caller cancels.

Prefer a facade around the provider SDK so deterministic tests can script delegate events. The AdMob adapter demonstrates this boundary; only its live facade imports Google Mobile Ads.

## See Also

- <doc:installation>
- <doc:lifecycle-and-privacy>
