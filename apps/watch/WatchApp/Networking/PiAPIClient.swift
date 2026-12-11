import Foundation

/// Every way a request can fail, in words a person can act on.
nonisolated enum PiError: Error, Equatable, Sendable {
    case notConfigured(String)
    case unauthorized
    case timeout
    case unreachable
    case noNetwork
    case badResponse(Int)
    case malformed
    case pairingRejected

    var message: String {
        switch self {
        case .notConfigured(let why): why
        case .unauthorized: "Token rejected. Check it in Settings."
        case .timeout: "Pi did not answer in time."
        case .unreachable: "Can't reach the Pi. Same Wi-Fi?"
        case .noNetwork: "Watch is offline."
        case .badResponse(let code): "Pi answered with error \(code)."
        case .malformed: "Pi sent data the app can't read."
        case .pairingRejected: "Code wrong or expired. Make a new one on the Pi."
        }
    }

    var short: String {
        switch self {
        case .notConfigured: "Set up"
        case .unauthorized: "Bad token"
        case .timeout: "Timeout"
        case .unreachable: "Unreachable"
        case .noNetwork: "No network"
        case .badResponse: "Server error"
        case .malformed: "Bad data"
        case .pairingRejected: "Bad code"
        }
    }
}

/// Anything that can supply Pi data: the real client, demo mode, or a test fake.
protocol PiDataSource: Sendable {
    func health() async throws(PiError) -> HealthDTO
    func status() async throws(PiError) -> SystemStatus
    func aiState() async throws(PiError) -> AIStateDTO
    func aiResponse() async throws(PiError) -> AIResponseDTO
}

nonisolated final class PiAPIClient: PiDataSource {
    private let endpoint: Endpoint
    private let token: String?
    private let session: URLSession

    init(endpoint: Endpoint, token: String?, timeout: TimeInterval = 4) {
        self.endpoint = endpoint
        self.token = token
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        session = URLSession(configuration: config)
    }

    deinit { session.invalidateAndCancel() }

    func health() async throws(PiError) -> HealthDTO { try await get("health", auth: false) }
    func status() async throws(PiError) -> SystemStatus { try await get("status") }
    func aiState() async throws(PiError) -> AIStateDTO { try await get("ai/state") }
    func aiResponse() async throws(PiError) -> AIResponseDTO { try await get("ai/response") }

    /// Trades a 6-digit pairing code (shown on the Pi) for the API token. Needs no token itself.
    func claimPairing(code: String) async throws(PiError) -> PairResultDTO {
        let base: URL
        do { base = try endpoint.baseURL() } catch {
            throw .notConfigured(error == .badPort ? "Port must be 1–65535." : "Enter the Pi's hostname or IP.")
        }
        var request = URLRequest(url: base.appending(path: "pair/claim"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(PairClaimDTO(code: code))
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.map(error)
        } catch {
            throw .unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw .malformed }
        switch http.statusCode {
        case 200: break
        case 403, 422: throw .pairingRejected
        default: throw .badResponse(http.statusCode)
        }
        do { return try JSONDecoder().decode(PairResultDTO.self, from: data) } catch { throw .malformed }
    }

    private func get<T: Decodable & Sendable>(_ path: String, auth: Bool = true) async throws(PiError) -> T {
        let base: URL
        do { base = try endpoint.baseURL() } catch {
            throw .notConfigured(error == .badPort ? "Port must be 1–65535." : "Enter the Pi's hostname or IP.")
        }
        var request = URLRequest(url: base.appending(path: path))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if auth {
            guard let token, !token.isEmpty else { throw .notConfigured("Pair with the Pi in Settings.") }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.map(error)
        } catch {
            throw .unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw .malformed }
        switch http.statusCode {
        case 200: break
        case 401, 403: throw .unauthorized
        default: throw .badResponse(http.statusCode)
        }
        do { return try APICoding.decoder().decode(T.self, from: data) } catch { throw .malformed }
    }

    static func map(_ error: URLError) -> PiError {
        switch error.code {
        case .timedOut: .timeout
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .internationalRoamingOff: .noNetwork
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .badServerResponse,
             .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection: .unreachable
        case .userAuthenticationRequired: .unauthorized
        case .cannotParseResponse, .cannotDecodeContentData, .cannotDecodeRawData: .malformed
        default: .unreachable
        }
    }
}
