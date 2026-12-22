import Foundation
import CupoCore

/// Evaluates a schema 1 declarative definition against injected HTTP, secret and settings.
///
/// The evaluator is pure with respect to external state: it reads only through the HTTP client and
/// never accesses the keychain, files or environment variables.
public enum DeclarativeEvaluator {
    public struct Result: Sendable, Equatable {
        public var planName: String?
        public var windows: [QuotaWindow]
        public var facts: [UsageFact]

        public init(planName: String?, windows: [QuotaWindow], facts: [UsageFact]) {
            self.planName = planName
            self.windows = windows
            self.facts = facts
        }
    }

    /// Executes the definition's requests and maps the responses to a reading.
    public static func read(
        definition: DeclarativeDefinition,
        secret: String,
        settings: [String: String],
        using http: any HTTPClient,
        now: Date
    ) async throws -> Result {
        guard !secret.isEmpty else {
            throw ProviderError.needsAuthentication("Check the API key.")
        }

        var responses: [String: JSONValue] = [:]
        var captures: [String: JSONValue] = [:]

        for request in definition.requests {
            let url = try resolveURL(request.urlTemplate, secret: secret, settings: settings, captures: captures, selfHosted: definition.selfHosted, now: now)
            var headers: [String: String] = [:]
            for (name, value) in request.headers {
                headers[name] = resolveTemplate(value, secret: secret, settings: settings, captures: captures, now: now, percentEncode: false)
            }
            let body: Data?
            if let templateBody = request.body {
                let resolved = resolveJSON(templateBody, secret: secret, settings: settings, captures: captures, now: now)
                body = try JSONSerialization.data(withJSONObject: jsonObject(resolved), options: [.fragmentsAllowed, .sortedKeys])
            } else {
                body = nil
            }

            let httpRequest = HTTPRequest(method: request.method, url: url, headers: headers, body: body)
            let response: HTTPResponse
            do {
                response = try await http.send(httpRequest)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as ProviderError {
                throw error
            } catch {
                throw ProviderError.network(NetworkMessages.connectionFailed)
            }

            try mapStatus(response, okStatuses: request.okStatuses, now: now)

            let payload: JSONValue
            do {
                payload = try JSONValue.parse(response.body)
            } catch {
                throw ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
            }
            responses[request.id] = payload

            for capture in request.captures {
                guard let value = value(at: capture.path, in: payload, settings: settings), !value.isNull else {
                    throw ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
                }
                captures[capture.name] = value
            }
        }

        let defaultRequestID = definition.requests.first?.id
        let planName = resolvePlan(definition.plan, responses: responses, settings: settings, defaultRequestID: defaultRequestID)
        let windows = definition.windows.compactMap { resolveWindow($0, responses: responses, settings: settings, now: now, defaultRequestID: defaultRequestID) }
        let facts = definition.facts.compactMap { resolveFact($0, responses: responses, settings: settings, defaultRequestID: defaultRequestID) }

        guard planName != nil || !windows.isEmpty || !facts.isEmpty else {
            throw ProviderError.invalidResponse("The provider sent a response Cupo could not read.")
        }
        return Result(planName: planName, windows: windows, facts: facts)
    }
}
