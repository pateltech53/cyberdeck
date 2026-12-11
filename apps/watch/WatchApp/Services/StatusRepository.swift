import Foundation
import Observation
import WidgetKit

/// The one place that talks to the Pi. Views read from it; they never fetch.
///
/// Lifecycle: `resume()` when the app becomes active, `pause()` when it goes
/// inactive. Nothing polls in the background; see `backgroundRefresh()`.
@MainActor
@Observable
final class StatusRepository {
    enum Link: Equatable {
        case idle            // not started
        case connecting      // first request in flight
        case online
        case failing(PiError)
        case demo
    }

    private(set) var status: SystemStatus?
    private(set) var statusAt: Date?
    private(set) var ai: AIStateDTO?
    private(set) var aiAt: Date?
    private(set) var link: Link = .idle
    /// The last answer seen, kept after the assistant goes back to idle.
    private(set) var lastAnswer: String?
    private(set) var consecutiveFailures = 0
    private(set) var isPolling = false
    /// Demo mode's manual override of the AI state.
    var demoForced: BackendAIState? { didSet { if link == .demo { Task { await refreshOnce() } } } }

    let settings: AppSettings
    private let cache: StatusCache
    private let makeSource: @MainActor (AppSettings) -> any PiDataSource
    private var pollTask: Task<Void, Never>?
    private var demoStart = Date.now
    private var lastWidgetReload = Date.distantPast
    private var lastWidgetMood: CompanionMood?

    init(settings: AppSettings,
         cache: StatusCache = .standard,
         makeSource: (@MainActor (AppSettings) -> any PiDataSource)? = nil) {
        self.settings = settings
        self.cache = cache
        self.makeSource = makeSource ?? { s in PiAPIClient(endpoint: s.endpoint, token: KeychainStore.readToken()) }
        restoreCache()
    }

    // MARK: Derived state

    var isDemo: Bool { settings.demoMode }
    var isLive: Bool { link == .online || link == .demo }

    var mood: CompanionMood { CompanionMood.from(ai?.state, reachable: isLive) }

    var error: PiError? { if case .failing(let e) = link { e } else { nil } }

    /// Data older than three refresh intervals (or any data while the link is
    /// down) is shown as stale, never as live.
    func isStale(at date: Date) -> Bool {
        guard isLive, let statusAt else { return true }
        return date.timeIntervalSince(statusAt) > max(15, settings.refreshSeconds * 3)
    }

    // MARK: Lifecycle

    func resume() {
        guard pollTask == nil else { return }
        if settings.demoMode { link = .demo; demoStart = .now } else if link == .idle || link == .demo { link = .connecting }
        isPolling = true
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshOnce()
                guard let delay = self.nextDelay() else { break }
                try? await Task.sleep(for: .seconds(delay))
            }
            self?.isPolling = false
        }
    }

    func pause() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
        persist()
    }

    /// After settings change: forget failures and start over.
    func restart() {
        pause()
        consecutiveFailures = 0
        link = .idle
        if !settings.demoMode, status?.serviceStatus == "demo" {
            // Never let demo numbers linger as if they came from the Pi.
            status = nil; statusAt = nil; ai = nil; aiAt = nil
        }
        resume()
    }

    /// nil = stop polling until something changes (bad config or token).
    func nextDelay() -> TimeInterval? {
        let base = settings.refreshSeconds
        switch link {
        case .demo: return min(base, 2)
        case .online:
            // AI faces should react quickly while the assistant is busy.
            let busy = [.listening, .thinking, .responding].contains(mood)
            return busy ? min(base, 2) : base
        case .failing(.notConfigured), .failing(.unauthorized): return nil
        case .failing:
            // 5 → 10 → 20 → 40 → 60 s: gentle on the battery when the Pi is away.
            return min(60, base * pow(2, Double(max(0, consecutiveFailures - 1))))
        case .idle, .connecting: return base
        }
    }

    // MARK: Fetching

    func refreshOnce() async {
        if settings.demoMode {
            link = .demo
            apply(status: .success(DemoDataSource.status(at: .now, start: demoStart)),
                  ai: .success(DemoDataSource.ai(at: .now, start: demoStart, forced: demoForced)))
            return
        }
        let source = makeSource(settings)
        async let s = Self.result { () async throws(PiError) -> SystemStatus in try await source.status() }
        async let a = Self.result { () async throws(PiError) -> AIStateDTO in try await source.aiState() }
        let (statusResult, aiResult) = await (s, a)
        apply(status: statusResult, ai: aiResult)
    }

    func apply(status statusResult: Result<SystemStatus, PiError>, ai aiResult: Result<AIStateDTO, PiError>) {
        let now = Date.now
        switch statusResult {
        case .success(let value):
            status = value
            statusAt = now
            consecutiveFailures = 0
            if !settings.demoMode { link = .online }
        case .failure(let error):
            consecutiveFailures += 1
            link = .failing(error)
        }
        switch aiResult {
        case .success(let value):
            ai = value
            aiAt = now
            if let preview = value.preview, !preview.isEmpty { lastAnswer = preview }
        case .failure:
            // The Pi answered but the AI endpoint did not: show the AI as offline,
            // keep the system data live.
            if case .success = statusResult {
                ai = AIStateDTO(state: .offline, message: "AI service not answering", model: nil,
                                generating: false, preview: nil, changedAt: now)
            }
        }
        if isLive { publishSnapshot() }
    }

    nonisolated private static func result<T: Sendable>(
        _ op: @Sendable () async throws(PiError) -> T
    ) async -> Result<T, PiError> {
        do { return .success(try await op()) } catch { return .failure(error) }
    }

    /// Fetches the latest answer for the answer sheet (GET /ai/response).
    func loadLatestAnswer() async {
        if settings.demoMode {
            lastAnswer = lastAnswer ?? DemoDataSource.previews[0]
            return
        }
        let source = makeSource(settings)
        if let response = try? await source.aiResponse(), let preview = response.preview, !preview.isEmpty {
            lastAnswer = preview
        }
    }

    /// For the Settings "Test connection" button.
    func testConnection() async -> Result<String, PiError> {
        let source = makeSource(settings)
        do {
            let health = try await source.health()
            let status = try await source.status()
            return .success("Connected to \(status.hostname) · v\(health.version)")
        } catch {
            return .failure(error)
        }
    }

    // MARK: Cache and complication

    private func restoreCache() {
        guard let cached = cache.load() else { return }
        status = cached.status
        statusAt = cached.statusAt
        ai = cached.ai
        aiAt = cached.aiAt
    }

    func persist() {
        guard !settings.demoMode else { return } // demo data is never cached as real
        cache.save(CachedState(status: status, statusAt: statusAt, ai: ai, aiAt: aiAt))
    }

    private func publishSnapshot() {
        guard let status, let statusAt else { return }
        SharedSnapshot(hostname: status.hostname, cpuPercent: status.cpuPercent, cpuTempC: status.cpuTempC,
                       mood: mood, updatedAt: statusAt, isDemo: settings.demoMode).save()
        // WidgetKit has a daily reload budget: reload on a mood change or every 10 min at most.
        if lastWidgetMood != mood || Date.now.timeIntervalSince(lastWidgetReload) > 600 {
            lastWidgetMood = mood
            lastWidgetReload = .now
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// One fetch for a scheduled background refresh. No loop, no retries.
    func backgroundRefresh() async {
        guard !settings.demoMode else { return }
        await refreshOnce()
        persist()
    }
}
