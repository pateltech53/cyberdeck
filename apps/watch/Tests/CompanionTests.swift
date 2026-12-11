import Foundation
import Testing
@testable import CyberdeckCompanion

// MARK: JSON decoding

private let statusJSON = """
{"hostname":"cyberdeck","cpu_percent":12.5,"cpu_temp_c":51.3,
 "memory":{"used_bytes":2000000000,"total_bytes":8000000000,"percent":25.0},
 "storage":{"used_bytes":10,"total_bytes":100,"percent":10.0},
 "uptime_seconds":3600,"boot_time":"2026-11-26T19:21:27Z",
 "network":{"connected":true,"interfaces":[{"name":"wlan0","ipv4":"192.168.1.5","is_up":true,"kind":"wifi"}]},
 "service_status":"ok","ai_service":"thinking","measured_at":"2026-12-10T17:13:42.682099Z"}
"""

@Test func decodesStatusFromThePi() throws {
    let s = try APICoding.decoder().decode(SystemStatus.self, from: Data(statusJSON.utf8))
    #expect(s.hostname == "cyberdeck")
    #expect(s.cpuPercent == 12.5)
    #expect(s.cpuTempC == 51.3)
    #expect(s.network.interfaces.first?.isUp == true)
    #expect(s.aiService == .thinking)
    #expect(s.bootTime != nil)
}

@Test func decodesMissingMetricsAsNil() throws {
    let json = statusJSON
        .replacingOccurrences(of: "\"cpu_temp_c\":51.3", with: "\"cpu_temp_c\":null")
        .replacingOccurrences(of: "\"uptime_seconds\":3600,", with: "")
        .replacingOccurrences(of: "{\"used_bytes\":10,\"total_bytes\":100,\"percent\":10.0}", with: "{}")
    let s = try APICoding.decoder().decode(SystemStatus.self, from: Data(json.utf8))
    #expect(s.cpuTempC == nil)
    #expect(s.uptimeSeconds == nil)
    #expect(s.storage.percent == nil)
    #expect(MetricLevel.temperature(s.cpuTempC) == .unavailable)
    #expect(DeckFormat.temperature(s.cpuTempC, celsius: true) == "--")
}

@Test func unknownAIStateDoesNotBreakDecoding() throws {
    let json = #"{"state":"dreaming","generating":false,"changed_at":"2026-12-10T17:13:39Z"}"#
    let ai = try APICoding.decoder().decode(AIStateDTO.self, from: Data(json.utf8))
    #expect(ai.state == .unknown)
    #expect(CompanionMood.from(ai.state, reachable: true) == .idle)
}

@Test func malformedJSONThrows() {
    #expect(throws: (any Error).self) {
        try APICoding.decoder().decode(SystemStatus.self, from: Data("{\"hostname\":".utf8))
    }
}

@Test(arguments: ["2026-12-10T17:13:42.682099Z", "2026-12-10T17:13:42Z", "2026-12-10T17:13:42.5+00:00"])
func parsesPythonDates(_ raw: String) {
    #expect(APICoding.parseISO8601(raw) != nil)
}

// MARK: State mapping

@Test func mapsEveryPiStateToAWatchState() {
    let expected: [BackendAIState: CompanionMood] = [
        .idle: .idle, .listening: .listening, .processing: .thinking, .thinking: .thinking,
        .responding: .responding, .error: .error, .offline: .offline, .unknown: .idle,
    ]
    for (backend, mood) in expected {
        #expect(CompanionMood.from(backend, reachable: true) == mood, "\(backend)")
    }
}

@Test func unreachablePiIsAlwaysOffline() {
    for backend in BackendAIState.allCases {
        #expect(CompanionMood.from(backend, reachable: false) == .offline)
    }
    #expect(CompanionMood.from(nil, reachable: true) == .offline)
}

@Test func thresholds() {
    #expect(MetricLevel.cpu(10) == .normal)
    #expect(MetricLevel.cpu(70) == .elevated)
    #expect(MetricLevel.cpu(90) == .high)
    #expect(MetricLevel.temperature(81) == .high)
    #expect(MetricLevel.cpu(.nan) == .unavailable)
}

// MARK: Configuration

@Test func endpointValidation() throws {
    #expect(try Endpoint(host: "raspberrypi.local", port: 8765).baseURL().absoluteString == "http://raspberrypi.local:8765/api/v1/")
    #expect(try Endpoint(host: " http://192.168.1.5/ ", port: 80).baseURL().absoluteString == "http://192.168.1.5:80/api/v1/")
    #expect(throws: Endpoint.Problem.emptyHost) { try Endpoint(host: "  ", port: 8765).baseURL() }
    #expect(throws: Endpoint.Problem.badPort) { try Endpoint(host: "pi", port: 0).baseURL() }
    #expect(throws: Endpoint.Problem.badHost) { try Endpoint(host: "my pi", port: 1).baseURL() }
}

@Test func networkErrorsMapToReadableProblems() {
    #expect(PiAPIClient.map(URLError(.timedOut)) == .timeout)
    #expect(PiAPIClient.map(URLError(.cannotConnectToHost)) == .unreachable)
    #expect(PiAPIClient.map(URLError(.notConnectedToInternet)) == .noNetwork)
}

@Test func clientWithoutTokenRefusesBeforeTheNetwork() async {
    let client = PiAPIClient(endpoint: Endpoint(host: "127.0.0.1", port: 9), token: nil)
    await #expect(throws: PiError.notConfigured("Pair with the Pi in Settings.")) { try await client.status() }
}

// MARK: Repository: offline, stale, cache

struct FakeSource: PiDataSource {
    var statusResult: Result<SystemStatus, PiError>
    var aiResult: Result<AIStateDTO, PiError>
    func health() async throws(PiError) -> HealthDTO { HealthDTO(ok: true, service: "t", version: "1", time: .now) }
    func status() async throws(PiError) -> SystemStatus { try statusResult.get() }
    func aiState() async throws(PiError) -> AIStateDTO { try aiResult.get() }
    func aiResponse() async throws(PiError) -> AIResponseDTO { AIResponseDTO(preview: nil, complete: true, updatedAt: nil) }
}

@MainActor
private func makeRepo(_ source: FakeSource, cache: StatusCache? = nil) -> StatusRepository {
    let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    let settings = AppSettings(defaults: defaults)
    let cache = cache ?? StatusCache(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json"))
    return StatusRepository(settings: settings, cache: cache, makeSource: { _ in source })
}

private func sampleStatus() throws -> SystemStatus {
    try APICoding.decoder().decode(SystemStatus.self, from: Data(statusJSON.utf8))
}

private let sampleAI = AIStateDTO(state: .responding, message: nil, model: "m", generating: true, preview: "Hi", changedAt: .now)

@MainActor @Test func onlineFetchShowsLiveData() async throws {
    let repo = makeRepo(FakeSource(statusResult: .success(try sampleStatus()), aiResult: .success(sampleAI)))
    await repo.refreshOnce()
    #expect(repo.link == .online)
    #expect(repo.mood == .responding)
    #expect(repo.isStale(at: .now) == false)
}

@MainActor @Test func offlineKeepsLastDataButMarksItStale() async throws {
    var source = FakeSource(statusResult: .success(try sampleStatus()), aiResult: .success(sampleAI))
    let repo = makeRepo(source)
    await repo.refreshOnce()
    source.statusResult = .failure(.unreachable)
    source.aiResult = .failure(.unreachable)
    let failing = makeRepo(source)
    failing.apply(status: .success(try sampleStatus()), ai: .success(sampleAI))
    failing.apply(status: .failure(.unreachable), ai: .failure(.unreachable))
    #expect(failing.status != nil)                 // last known data kept
    #expect(failing.isStale(at: .now))              // …but never shown as live
    #expect(failing.mood == .offline)
    #expect(failing.error == .unreachable)
}

@MainActor @Test func aiDownWhilePiUpShowsAIOffline() async throws {
    let repo = makeRepo(FakeSource(statusResult: .success(try sampleStatus()), aiResult: .failure(.badResponse(500))))
    await repo.refreshOnce()
    #expect(repo.link == .online)
    #expect(repo.mood == .offline)
    #expect(repo.ai?.message == "AI service not answering")
}

@MainActor @Test func backoffGrowsAndStopsOnBadToken() throws {
    let repo = makeRepo(FakeSource(statusResult: .failure(.timeout), aiResult: .failure(.timeout)))
    repo.apply(status: .failure(.timeout), ai: .failure(.timeout))
    let first = try #require(repo.nextDelay())
    repo.apply(status: .failure(.timeout), ai: .failure(.timeout))
    repo.apply(status: .failure(.timeout), ai: .failure(.timeout))
    let third = try #require(repo.nextDelay())
    #expect(third > first)
    for _ in 0..<10 { repo.apply(status: .failure(.timeout), ai: .failure(.timeout)) }
    #expect(repo.nextDelay() == 60)
    repo.apply(status: .failure(.unauthorized), ai: .failure(.unauthorized))
    #expect(repo.nextDelay() == nil)             // no point retrying a wrong token
}

@MainActor @Test func cachedStatusIsRestoredOnLaunch() async throws {
    let cache = StatusCache(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json"))
    let repo = makeRepo(FakeSource(statusResult: .success(try sampleStatus()), aiResult: .success(sampleAI)), cache: cache)
    await repo.refreshOnce()
    repo.persist()
    let relaunched = makeRepo(FakeSource(statusResult: .failure(.unreachable), aiResult: .failure(.unreachable)), cache: cache)
    #expect(relaunched.status?.hostname == "cyberdeck")
    #expect(relaunched.isStale(at: .now))          // restored, not live until a fetch succeeds
    #expect(relaunched.mood == .offline)
}

// MARK: Animation

@Test func poseBlendsSmoothlyBetweenStates() {
    let at0 = BerryMotion.pose(at: 100, mood: .error, previous: .idle, changedAt: 100, amp: 1)
    let mid = BerryMotion.pose(at: 100.2, mood: .error, previous: .idle, changedAt: 100, amp: 1)
    let done = BerryMotion.pose(at: 101, mood: .error, previous: .idle, changedAt: 100, amp: 1)
    #expect(at0.cross < 0.01)                       // starts as the old face
    #expect(mid.cross > 0 && mid.cross < 1)         // passes through
    #expect(done.cross == 1)                        // ends as the new face
}

@Test func poseIsAPureFunctionOfTime() {
    // TimelineView may ask for any date, including future ones: same date, same frame.
    let a = BerryMotion.pose(.idle, t: 5000.25, since: 3, previous: nil, amp: 1)
    let b = BerryMotion.pose(.idle, t: 5000.25, since: 3, previous: nil, amp: 1)
    #expect(a == b)
}

@Test func animationOffMeansNoMovement() {
    let still = BerryMotion.pose(.responding, t: 3.3, since: 0.5, previous: nil, amp: 0)
    #expect(still.hop == 0 && still.tilt == 0 && still.x == 0)
    #expect(still.happy == 1)                       // the expression stays
}

@Test func everyMoodHasADistinctFace() {
    let faces = CompanionMood.allCases.map { m -> [Double] in
        let p = BerryMotion.pose(m, t: 1, since: 10, previous: nil, amp: 0)
        return [p.pill, p.happy, p.bar, p.cross, p.waveform, p.think, p.warn, p.sleep, p.eyeDim]
    }
    #expect(Set(faces.map { $0.description }).count == CompanionMood.allCases.count)
}

@Test func freshnessWording() {
    let now = Date.now
    #expect(FreshnessLabel.text(updatedAt: now, stale: false, demo: false, now: now) == "LIVE")
    #expect(FreshnessLabel.text(updatedAt: now.addingTimeInterval(-240), stale: true, demo: false, now: now) == "CACHED · 4m AGO")
    #expect(FreshnessLabel.text(updatedAt: nil, stale: true, demo: false, now: now) == "NO DATA YET")
    #expect(FreshnessLabel.text(updatedAt: now, stale: false, demo: true, now: now) == "DEMO DATA")
}

// MARK: Pairing code entry

@Test func pairCodeEntryTakesSixDigitsOnly() {
    var e = PairCodeEntry()
    for d in [1, 2, 3, 4, 5, 6, 7] { e.append(d) }
    #expect(e.digits == "123456")
    #expect(e.isComplete)
    e.deleteLast()
    #expect(e.digits == "12345" && !e.isComplete)
    e.append(42) // not a digit
    #expect(e.digits == "12345")
    e.clear()
    #expect(e.digits.isEmpty)
}

@Test func pairingRejectedHasAFriendlyMessage() {
    #expect(PiError.pairingRejected.message.contains("expired"))
}
