import Foundation

/// Waits until `condition` holds, checking every few milliseconds, for at most `limit` of wall-clock time. The
/// limit is a safety net, never the thing a test measures: a loaded runner stretches each sleep, so a budget
/// counted in iterations ran out early (design/11 §3). Never spins `RunLoop.main`.
@MainActor
func eventually(within limit: Duration = .seconds(60), _ condition: @MainActor () -> Bool) async {
    let end = ContinuousClock.now + limit
    while !condition(), ContinuousClock.now < end {
        try? await Task.sleep(for: .milliseconds(5))
    }
}

/// `eventually` for tests and closures off the main actor.
func waitUntil(within limit: Duration = .seconds(60), _ condition: @Sendable () -> Bool) async {
    let end = ContinuousClock.now + limit
    while !condition(), ContinuousClock.now < end {
        try? await Task.sleep(for: .milliseconds(5))
    }
}
