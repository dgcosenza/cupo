# Adding a provider definition

This guide explains how to add a service to Cupo as a declarative definition. A definition is one JSON file under `providers/definitions/`, together with its conformance cases under `providers/conformance/<id>/`.

The format is normative. [providers/SCHEMA.md](../providers/SCHEMA.md) decides every question about what a definition may contain. Schema 1 is final. If this guide and the schema disagree, the schema wins, and the disagreement should be reported.

Before you start, read `providers/SCHEMA.md` completely, and the secrets rules in [docs/CONTRIBUTING.md](CONTRIBUTING.md), section 2.

## 1. Check that a definition is the right form

A service fits the declarative format when its documentation describes a usage, quota or balance endpoint that one or two HTTPS requests can read with an API key, and when its JSON answer carries the figures in fields that a path can name.

A service does not fit when reading it needs any of the following: a sign-in token that an official tool renews, browser cookies, a password, a local file or a command-line tool, arithmetic, conditionals, scripting, or a flow that needs more than a value captured from an earlier request. The format describes none of these. Such a service is written as code, or tracked by hand when it has no machine-readable source.

The format describes a request body only for `POST`, as a JSON value whose strings are templates. If the documented call needs anything else that `providers/SCHEMA.md` does not describe, open an issue before you write anything, because the format would have to change.

## 2. Find the vendor's documentation

Use only the vendor's own documentation: its API reference, its official OpenAPI file, or the source of its official SDK. Open every link you cite, and check that it belongs to the vendor's domain.

A public open-source client that calls the endpoint may confirm an endpoint, a header or a field name, but it is never the primary source. If only a third-party source exists, say so in the pull request, give that source as the documentation link, explain why it was needed, and keep the status `experimental`.

Never invent an endpoint, a header or a field name. If the documentation does not state it, the definition does not contain it.

Write down, from the documentation:

- the method and the exact URL;
- the name and the format of the authentication header;
- the response fields that carry the figures;
- the units, for example whole units or cents, tokens, characters, requests or money;
- the period and the reset rule;
- the status codes that mean "not signed in", "rate limited" and "no usage yet";
- the page where a person sees their own usage, for the usage page link.

## 3. Write the definition

Create `providers/definitions/<id>.json`. The file name and the `id` field carry the same value, in lower case with ASCII letters, digits and hyphens. Use two-space indentation, UTF-8, and a final newline.

This shape uses invented values and reserved domain names:

```json
{
  "schema": 1,
  "id": "example-service",
  "displayName": "Example Service",
  "vendor": "Example Ltd",
  "summary": "Monthly quota of the Example Service API.",
  "status": "experimental",
  "documentation": "https://docs.example.com/api/usage",
  "fallbackSymbol": "cpu",
  "tintHex": "#2563EB",
  "usagePageURL": "https://app.example.com/usage",
  "credentials": {
    "secret": { "label": "API key", "env": ["EXAMPLE_SERVICE_API_KEY"] },
    "settings": []
  },
  "requests": [
    {
      "id": "usage",
      "method": "GET",
      "url": "https://api.example.com/v1/usage",
      "headers": { "Authorization": "Bearer {{secret}}" }
    }
  ],
  "windows": [
    {
      "id": "monthly",
      "title": "Monthly",
      "kind": "monthly",
      "used": { "path": "data.used" },
      "limit": { "path": "data.limit" },
      "resetsAt": { "path": "data.resets_at", "format": "rfc3339" },
      "note": "{{remaining}} of {{limit}} left"
    }
  ],
  "facts": []
}
```

Check these rules before you save the file. `providers/SCHEMA.md` is the reference for each of them.

- `"schema": 1`, and `"status": "experimental"`. A new definition always starts as experimental. An unknown key is an error.
- `documentation` is the vendor page that a reviewer can open. `usagePageURL` is the page where a person sees their usage. Use https addresses for both.
- Every request URL is https, and its host is written in full in the definition. A placeholder may fill a path segment or a query value, never the scheme, the host or the port. A self-hosted gateway is the one exception: it declares `"selfHosted": true` and a `baseURL` setting, as `providers/SCHEMA.md` describes.
- The secret appears only in a header value, as `{{secret}}`, and never in a URL or a body. List the environment variable names that may hold it in `credentials.secret.env`. A definition has one secret.
- Declare each user-editable setting in `credentials.settings` with its `key` (lower camel case), `label`, `placeholder`, `help` and `required`. `{{setting:key}}` names it.
- A number or a text read from an answer is a source object, `{ "from", "path", "scale", "negate", "aggregate" }`. `from` names a request and defaults to the first one, so a window does not name a request itself. Paths use dotted keys, `[n]` for an array index and `[key=value]` for the first array element whose field has that value. JSON `null`, a missing key, an index out of range and a wrong type all mean missing. A number may be a JSON number or a string that holds one.
- Choose the field that matches the quantity the vendor reports: `percentUsed`, `percentRemaining`, `fractionUsed`, `fractionRemaining`, or the `used`, `remaining` and `limit` amounts. Use `scale` to turn cents into units. The conformance cases must show any conversion.
- A window needs `used` and `limit`, or `remaining` and `limit`, or one of the percentage or fraction sources. A window whose limit is not above zero is left out.
- `resetsAt` is `{ "path", "format" }`, with `format` `rfc3339`, `epochSeconds` or `epochMilliseconds`; or it is `{ "rule": "nextMidnightUTC" }` or `{ "rule": "startOfNextMonthUTC" }`; or it is absent. An `rfc3339` value needs an offset. `kind` (`fiveHour`, `daily`, `weekly` or `monthly`) or `periodSeconds` gives the duration.
- A fact has a `label`, a `value` (a source) and a `style`: `text`, `capitalized`, `number`, `compact`, `currency`, `percent` or `yesNo`. A `currency` style takes a fixed code, such as `"USD"`, or a source. `minus` is subtracted from `value`.
- A definition that needs anything that `providers/SCHEMA.md` does not describe is not a definition. Do not add fields to get around this.

## 4. Write the conformance cases

Create one file per case in `providers/conformance/<id>/`, named for the case in lower case with hyphens, for example `typical.json`, `auth-failure.json` or `at-limit.json`. Each case has these keys:

- `description`: one sentence about the case.
- `now`: a fixed UTC time, the reference time of the reading.
- `settings`: the values of the user-editable settings, or `{}`.
- `responses`: for each request id, the `status` and the `body` (or `bodyText` for an answer that is not JSON), or `{ "transportError": true }`.
- `expect`: a reading, or an error written as `{ "error": "<name>" }`.

A case may also have `expectRequests`: the requests the interpreter must make, in order, with the secret written as `<secret>`. Every definition has at least one case with it.

A reading lists `plan` when the definition has one, and the `windows` and `facts` to compare. Each window gives its `id`, `title`, `kind`, `usedFraction`, `resetsAt`, `durationSeconds` and `note`. Each fact gives its label and its rendered value. An error names one of the errors of `providers/SCHEMA.md`, and the names are the ones the existing cases use:

- `needsAuthentication` for HTTP 401 and 403;
- `rateLimited` for HTTP 429, with `retryAfterSeconds` when the answer gives it;
- `network` for a transport failure and for HTTP 5xx;
- `unavailable` for any other status that the request does not list in `okStatuses`;
- `invalidResponse` for a body that is not JSON, and for a reading with no window and no fact.

This case uses invented values:

```json
{
  "description": "A typical month, a quarter of the allowance used.",
  "now": "2026-10-12T15:00:00Z",
  "settings": {},
  "responses": {
    "usage": {
      "status": 200,
      "body": {
        "data": { "used": 25000, "limit": 100000, "resets_at": "2026-11-01T00:00:00Z" }
      }
    }
  },
  "expect": {
    "windows": [
      { "id": "monthly", "title": "Monthly", "kind": "monthly", "usedFraction": 0.25,
        "resetsAt": "2026-11-01T00:00:00Z", "durationSeconds": 2678400,
        "note": "75k of 100k left" }
    ],
    "facts": []
  }
}
```

The `note` text is what the interpreter produces. Copy its number format from the existing cases. The `durationSeconds` value is the length of the window: for a monthly window that ends on 1 November, it is the 31 days of October.

`providers/SCHEMA.md` requires at least these cases, each with its expected values computed by hand from the documented shape:

- a typical answer, with every window and fact that the definition defines;
- an answer at or over the limit, where a limit exists;
- an authentication failure;
- the oddest answer that the documentation allows.

Add the edge cases that the definition handles: a numeric string, a missing optional field, a zero limit (the window is left out) and the documented "no usage yet" answer. A "no usage yet" answer whose status is not 200 needs that status in `okStatuses`. Its body is then read as usual, and a body with no window and no fact is `invalidResponse`. Rate-limited and server-error cases are recommended as well.

Use invented values only. Never copy a real key, token, e-mail address, account identifier, organisation or project name from a real account, even into a conformance case.

## 5. Set the status

`experimental` is the only status that a new definition may have. It means that the definition is written from the vendor's documentation, has conformance cases, and has not yet been confirmed against a real account. `verified` is set only after the check in section 6.

A service with no machine-readable source is not a definition. It is tracked by hand, as a hand-maintained template (see `providers/SCHEMA.md`, Status).

## 6. What "verified" requires

Verification is the only step that calls a live endpoint. It is done by hand, by someone who holds the account, with that person's own credentials. A script, a scheduled job or an agent never performs it, as `docs/CONTRIBUTING.md`, section 2, rule 6 requires. Until the Swift interpreter is built, nobody can read a definition through Cupo, so verification waits for it.

1. The person reads the service through the definition as written, with an interpreter.
2. The reading matches the windows and facts that the definition produces. If the vendor's real answer differs from its documentation, correct the definition and its cases to the real shape, using invented values in the cases.
3. The person records in the pull request only the date, the Cupo version or commit, the fields that were confirmed, and that the reading succeeded. Never paste a key, a response body, an account identifier or an e-mail address, not even part of one.
4. The status changes to `verified` in the same pull request, or in a later one by a maintainer.

## 7. Open the pull request

Put the definition and its conformance cases in one pull request, using the template in `.github/PULL_REQUEST_TEMPLATE.md`. The description states:

- the documentation URLs, and the parts of the documentation that the definition uses;
- any third-party source, and why it was needed;
- the status, and why it has that status;
- anything that the schema could not express, which was therefore left out.

Write all user-facing text in professional English.

## 8. Common mistakes

- A third-party guide cited as the documentation.
- A percentage read as a fraction, or a fraction read as a percentage.
- A money amount in cents read as whole units. Use `scale`.
- A reset time without an offset. The `rfc3339` format needs one.
- A secret in a URL or a query string.
- A host taken from a response rather than from the documentation.
- A field that `providers/SCHEMA.md` does not list, such as a rule for an empty answer. Schema 1 has no such field; list the status in `okStatuses` instead.
- Real values left in a conformance case.
