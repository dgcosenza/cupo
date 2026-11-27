import Foundation
import CupoCore

extension DeclarativeDefinition {
    struct Parser {
        private let invalid = ProviderError.invalidResponse(
            "The declarative provider definition is invalid or uses unsupported syntax."
        )

        func parse(_ root: JSONValue) throws -> DeclarativeDefinition {
            let rootObject = try object(
                root,
                required: [
                    "schema", "id", "displayName", "vendor", "summary", "status", "documentation",
                    "fallbackSymbol", "tintHex", "credentials", "requests", "windows", "facts",
                ],
                optional: ["usagePageURL", "plan", "selfHosted"]
            )

            guard integer(rootObject["schema"]) == 1 else { throw invalid }
            let id = try text(rootObject["id"])
            guard id.range(of: "^[a-z0-9]+(?:-[a-z0-9]+)*$", options: .regularExpression) != nil else { throw invalid }

            let status = try text(rootObject["status"])
            guard status == "experimental" || status == "verified" else { throw invalid }

            let selfHosted = try bool(rootObject["selfHosted"]) ?? false
            let documentation = try httpsURL(rootObject["documentation"])

            let usagePageURL: URL?
            if let value = rootObject["usagePageURL"] {
                usagePageURL = try httpsURL(value)
            } else {
                usagePageURL = nil
            }

            let credentials = try parseCredentials(rootObject["credentials"])
            let requests = try parseRequests(rootObject["requests"], selfHosted: selfHosted)
            let windows = try parseWindows(rootObject["windows"])
            let facts = try parseFacts(rootObject["facts"])
            guard !windows.isEmpty || !facts.isEmpty else { throw invalid }

            let plan: Plan?
            if let value = rootObject["plan"] {
                plan = try parsePlan(value)
            } else {
                plan = nil
            }

            return DeclarativeDefinition(
                id: id,
                displayName: try text(rootObject["displayName"]),
                vendor: try text(rootObject["vendor"]),
                summary: try text(rootObject["summary"]),
                status: status,
                documentation: documentation,
                fallbackSymbol: try text(rootObject["fallbackSymbol"]),
                tintHex: try tintHex(rootObject["tintHex"]),
                usagePageURL: usagePageURL,
                credentials: credentials,
                requests: requests,
                windows: windows,
                facts: facts,
                plan: plan,
                selfHosted: selfHosted
            )
        }

        private func parseCredentials(_ value: JSONValue?) throws -> Credentials {
            let credFields = try object(value, required: ["secret", "settings"])
            let secretObject = try object(credFields["secret"], required: ["label", "env"], optional: ["help"])
            let label = try text(secretObject["label"])
            let env = try stringArray(secretObject["env"])
            let help = try secretObject["help"].map { try text($0) }
            for name in env {
                guard name.range(of: "^[A-Z][A-Z0-9_]*$", options: .regularExpression) != nil else { throw invalid }
            }

            let settings = try array(credFields["settings"]).map { value -> Setting in
                let fields = try object(value, required: ["key", "label", "placeholder", "help", "required"])
                let key = try text(fields["key"])
                guard key.range(of: "^[A-Za-z][A-Za-z0-9]*$", options: .regularExpression) != nil else { throw invalid }
                return Setting(
                    key: key,
                    label: try text(fields["label"]),
                    placeholder: try text(fields["placeholder"]),
                    help: try text(fields["help"]),
                    required: try bool(fields["required"]) ?? false
                )
            }
            return Credentials(secret: Secret(label: label, environmentNames: env, help: help), settings: settings)
        }

        private func parseRequests(_ value: JSONValue?, selfHosted: Bool) throws -> [Request] {
            let values = try array(value)
            guard !values.isEmpty, values.count <= 3 else { throw invalid }
            let requests = try values.map { value -> Request in
                let fields = try object(value, required: ["id", "method", "url", "headers"], optional: ["body", "okStatuses", "capture"])
                let id = try text(fields["id"])
                let method = try text(fields["method"])
                guard method == "GET" || method == "POST" else { throw invalid }
                let urlTemplate = try text(fields["url"])
                try rejectSecret(in: urlTemplate)
                try validateURLTemplate(urlTemplate, selfHosted: selfHosted)
                let headers = try stringObject(fields["headers"])
                try validateHeaderTemplates(headers)

                let body: JSONValue?
                if let bodyValue = fields["body"] {
                    guard method == "POST" else { throw invalid }
                    try rejectSecret(in: bodyValue)
                    body = bodyValue
                } else {
                    body = nil
                }

                let okStatuses: Set<Int>
                if let statusValue = fields["okStatuses"] {
                    let statuses = try array(statusValue).compactMap { integer($0) }
                    guard statuses.count == (statusValue.arrayValue?.count ?? 0),
                          statuses.allSatisfy({ (100...599).contains($0) }) else { throw invalid }
                    okStatuses = Set(statuses)
                } else {
                    okStatuses = [200]
                }

                let captures = try (fields["capture"].map { try array($0) } ?? []).map { value -> Capture in
                    let fields = try object(value, required: ["name", "path"])
                    let path = try sourcePath(fields["path"])
                    try rejectSecret(in: path)
                    return Capture(name: try text(fields["name"]), path: path)
                }

                return Request(
                    id: id, method: method, urlTemplate: urlTemplate, headers: headers,
                    body: body, okStatuses: okStatuses, captures: captures
                )
            }
            let ids = requests.map(\.id)
            guard Set(ids).count == ids.count else { throw invalid }
            return requests
        }

        private func parseWindows(_ value: JSONValue?) throws -> [Window] {
            try array(value).map { value in
                let fields = try object(
                    value,
                    required: ["id", "title"],
                    optional: [
                        "group", "kind", "kindFrom", "periodSeconds", "used", "limit", "remaining",
                        "percentUsed", "percentRemaining", "fractionUsed", "fractionRemaining", "resetsAt", "note",
                    ]
                )
                let kind = try fields["kind"].map { try text($0) }
                if let kind { guard ["fiveHour", "daily", "weekly", "monthly", "custom"].contains(kind) else { throw invalid } }

                let kindFrom: KindMap?
                if let value = fields["kindFrom"] {
                    let mapFields = try object(value, required: ["path", "map"], optional: ["from"])
                    let map = try stringObject(mapFields["map"])
                    for kind in map.values {
                        guard ["fiveHour", "daily", "weekly", "monthly", "custom"].contains(kind) else { throw invalid }
                    }
                    kindFrom = KindMap(path: try sourcePath(mapFields["path"]), from: try mapFields["from"].map { try text($0) }, map: map)
                } else {
                    kindFrom = nil
                }

                let periodSeconds = try fields["periodSeconds"].map { value -> Int in
                    guard let number = integer(value), number > 0 else { throw invalid }
                    return number
                }

                let resetsAt: ResetSource?
                if let value = fields["resetsAt"] {
                    resetsAt = try parseResetSource(value)
                } else {
                    resetsAt = nil
                }

                let id = try text(fields["id"])
                let title = try text(fields["title"])
                let group = try fields["group"].map { try text($0) }
                let note = try fields["note"].map { let note = try text($0); try rejectSecret(in: note); return note }
                try rejectSecret(in: id)
                try rejectSecret(in: title)
                if let group { try rejectSecret(in: group) }
                return Window(
                    id: id,
                    title: title,
                    group: group,
                    kind: kind,
                    kindFrom: kindFrom,
                    periodSeconds: periodSeconds,
                    used: try fields["used"].map { try parseValueSource($0) },
                    limit: try fields["limit"].map { try parseValueSource($0) },
                    remaining: try fields["remaining"].map { try parseValueSource($0) },
                    percentUsed: try fields["percentUsed"].map { try parseValueSource($0) },
                    percentRemaining: try fields["percentRemaining"].map { try parseValueSource($0) },
                    fractionUsed: try fields["fractionUsed"].map { try parseValueSource($0) },
                    fractionRemaining: try fields["fractionRemaining"].map { try parseValueSource($0) },
                    resetsAt: resetsAt,
                    note: note
                )
            }
        }

        private func parseFacts(_ value: JSONValue?) throws -> [Fact] {
            try array(value).map { value in
                let fields = try object(value, required: ["label", "value", "style"], optional: ["currency", "minus"])
                let style = try text(fields["style"])
                guard ["text", "capitalized", "number", "compact", "currency", "percent", "yesNo"].contains(style) else {
                    throw invalid
                }
                guard let valueField = fields["value"] else { throw invalid }
                let label = try text(fields["label"])
                try rejectSecret(in: label)
                return Fact(
                    label: label,
                    value: try parseValueSource(valueField),
                    style: style,
                    currency: try fields["currency"].map { try parseValueSource($0) },
                    minus: try fields["minus"].map { try parseValueSource($0) }
                )
            }
        }

        private func parsePlan(_ value: JSONValue) throws -> Plan {
            let fields = try object(value, required: ["path"], optional: ["from", "style"])
            let style = try fields["style"].map { try text($0) } ?? "text"
            guard style == "text" || style == "capitalized" else { throw invalid }
            return Plan(from: try fields["from"].map { try text($0) }, path: try sourcePath(fields["path"]), style: style)
        }

        private func parseValueSource(_ value: JSONValue) throws -> ValueSource {
            if let members = value.objectValue {
                if members.keys.contains("literal") {
                    let fields = try object(value, required: ["literal"])
                    let literal = fields["literal"] ?? .null
                    try rejectSecret(in: literal)
                    return .literal(literal)
                }
                let fields = try object(value, required: ["path"], optional: ["from", "scale", "negate", "aggregate"])
                let path = try sourcePath(fields["path"])
                let from = try fields["from"].map { try text($0) }
                let scale = try fields["scale"].map { try number($0) }
                let negate = try fields["negate"].map { try boolValue($0) } ?? false
                let aggregate: ValueSource.Aggregate?
                if let agg = fields["aggregate"] {
                    let name = try text(agg)
                    guard let value = ValueSource.Aggregate(rawValue: name) else { throw invalid }
                    aggregate = value
                } else {
                    aggregate = nil
                }
                return .path(from: from, path: path, scale: scale, negate: negate, aggregate: aggregate)
            }
            switch value {
            case .string, .number, .bool, .null:
                try rejectSecret(in: value)
                return .literal(value)
            default:
                throw invalid
            }
        }

        private func parseResetSource(_ value: JSONValue) throws -> ResetSource {
            guard let members = value.objectValue else { throw invalid }
            if members.keys.contains("rule") {
                let fields = try object(value, required: ["rule"])
                let ruleName = try text(fields["rule"])
                guard let rule = ResetSource.Rule(rawValue: ruleName) else { throw invalid }
                return ResetSource(source: .rule(rule))
            }
            let fields = try object(value, required: ["path", "format"], optional: ["from"])
            let formatName = try text(fields["format"])
            guard let format = ResetSource.Format(rawValue: formatName) else { throw invalid }
            return ResetSource(source: .path(from: try fields["from"].map { try text($0) }, path: try sourcePath(fields["path"]), format: format))
        }

        private func validateURLTemplate(_ template: String, selfHosted: Bool) throws {
            if selfHosted {
                guard template.hasPrefix("{{setting:baseURL}}") else { throw invalid }
                return
            }
            guard template.hasPrefix("https://") else { throw invalid }
            let head = template.split(separator: "/", omittingEmptySubsequences: false)
            guard head.count >= 3 else { throw invalid }
            let authority = head[2]
            guard !authority.contains("{{"), !authority.contains("}}"), !authority.isEmpty else { throw invalid }
        }

        /// The secret placeholder may appear only in header values. URL templates (including query), request bodies,
        /// capture/path selectors, facts, plans, notes and every other definition string reject `{{secret}}`, so the
        /// secret never reaches a URL, a body field or a rendered fact.
        private func validateHeaderTemplates(_ headers: [String: String]) throws {
            for (name, value) in headers {
                guard !name.isEmpty else { throw invalid }
                try rejectSecret(in: name)
                // `{{secret}}` is the only secret placeholder form accepted, and only in a header value.
                let withoutSecret = value.replacingOccurrences(of: "{{secret}}", with: "")
                guard !withoutSecret.contains("{{secret") else { throw invalid }
            }
        }

        private func rejectSecret(in text: String) throws {
            guard !text.contains("{{secret}}") else { throw invalid }
        }

        private func rejectSecret(in value: JSONValue) throws {
            switch value {
            case .string(let text):
                try rejectSecret(in: text)
            case .array(let values):
                for value in values { try rejectSecret(in: value) }
            case .object(let members):
                for (key, value) in members {
                    try rejectSecret(in: key)
                    try rejectSecret(in: value)
                }
            case .null, .bool, .number:
                break
            }
        }

        // MARK: - Primitives

        private func object(_ value: JSONValue?, required: Set<String>, optional: Set<String> = []) throws -> [String: JSONValue] {
            guard let members = value?.objectValue else { throw invalid }
            let keys = Set(members.keys)
            guard required.isSubset(of: keys), keys.isSubset(of: required.union(optional)) else { throw invalid }
            return members
        }

        private func array(_ value: JSONValue?) throws -> [JSONValue] {
            guard let values = value?.arrayValue else { throw invalid }
            return values
        }

        private func text(_ value: JSONValue?) throws -> String {
            guard let text = value?.stringValue,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid }
            return text
        }

        private func bool(_ value: JSONValue?) throws -> Bool? {
            guard let value else { return nil }
            guard case .bool(let flag) = value else { throw invalid }
            return flag
        }

        private func boolValue(_ value: JSONValue) throws -> Bool {
            guard case .bool(let flag) = value else { throw invalid }
            return flag
        }

        private func integer(_ value: JSONValue?) -> Int? {
            guard case .number(let number)? = value, number.isFinite,
                  number == number.rounded(.towardZero),
                  number >= Double(Int.min), number < Double(Int.max) else { return nil }
            return Int(number)
        }

        private func number(_ value: JSONValue) throws -> Double {
            guard case .number(let number) = value, number.isFinite else { throw invalid }
            return number
        }

        private func stringArray(_ value: JSONValue?) throws -> [String] {
            try array(value).map { try text($0) }
        }

        private func stringObject(_ value: JSONValue?) throws -> [String: String] {
            guard let members = value?.objectValue else { throw invalid }
            var result: [String: String] = [:]
            for (key, value) in members {
                guard !key.isEmpty else { throw invalid }
                result[key] = try text(value)
            }
            return result
        }

        private func httpsURL(_ value: JSONValue?) throws -> URL {
            let text = try text(value)
            guard let components = URLComponents(string: text),
                  components.scheme?.lowercased() == "https",
                  components.host?.isEmpty == false,
                  let url = components.url else { throw invalid }
            return url
        }

        private func tintHex(_ value: JSONValue?) throws -> String {
            let text = try text(value)
            guard text.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { throw invalid }
            return text
        }

        private func sourcePath(_ value: JSONValue?) throws -> String {
            let path = try text(value)
            try rejectSecret(in: path)
            // Allow dotted identifiers, [n], [key=value], [*], and key=value may include {{setting:...}}
            let pattern = #"^[A-Za-z_][A-Za-z0-9_-]*(\[(\d+|\*|[A-Za-z_][A-Za-z0-9_-]*=(\{\{setting:[A-Za-z][A-Za-z0-9]*\}\}|[^\]\.]+))\])?(\.[A-Za-z_][A-Za-z0-9_-]*(\[(\d+|\*|[A-Za-z_][A-Za-z0-9_-]*=(\{\{setting:[A-Za-z][A-Za-z0-9]*\}\}|[^\]\.]+))\])?)*$"#
            guard path.range(of: pattern, options: .regularExpression) != nil else { throw invalid }
            return path
        }
    }
}
