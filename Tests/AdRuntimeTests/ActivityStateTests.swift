import Testing
import AdRuntime

@MainActor struct ActivityStateTests {
    @Test func independentInterruptionsDoNotResumeEarly() {
        let activity = ActivityState()
        activity.setSceneActive(true)
        #expect(activity.canResumeActivity)
        let first = activity.beginInterruption()
        let second = activity.beginInterruption()
        activity.endInterruption(first)
        #expect(!activity.canResumeActivity)
        activity.endInterruption(first)
        #expect(activity.isInterrupted)
        activity.setSceneActive(false)
        activity.endInterruption(second)
        #expect(!activity.canResumeActivity)
        activity.setSceneActive(true)
        #expect(activity.canResumeActivity)
    }
}
