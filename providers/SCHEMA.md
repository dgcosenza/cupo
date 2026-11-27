# Provider definitions — the format (schema 1)

Most AI services that publish a usage, quota or balance endpoint are read the same way: one or two
HTTPS requests with an API key, then a few fields of a JSON answer. Cupo describes each of them in
one JSON file under `providers/definitions/`. Offline fixture evaluators in Swift exercise
selected definitions against the shared conformance cases under `providers/conformance/`. Full
schema-1 production interpretation and app integration are not implemented yet.

Cupo does not read browser cookies and does not ask for passwords. A service that can only be read
that way is covered as a hand-tracked agent instead.

This document is normative. A definition that needs anything it does not describe is not a
definition: the service is written as code, or the format is extended here first.

## Status

Every definition says how far it can be trusted, and Cupo shows that wherever it shows the service.

- `verified` — read successfully against a real account by a maintainer or contributor.
- `experimental` — written from the vendor's public documentation, with conformance cases, but not
  yet confirmed against a real account.

A service with no machine-readable source is not a definition; it is a hand-tracked template.

## Files

```
providers/
  definitions/<id>.json          one service; <id> is lower case with hyphens and equals the "id" inside
  conformance/<id>/<case>.json   inputs and the expected reading or error
  research/                      notes on sources, per batch
  SCHEMA.md                      this document
```

JSON files are UTF-8, indented with two spaces, with a final newline. Unknown keys are errors.

## A definition

```json
{
  "schema": 1,
  "id": "elevenlabs",
  "displayName": "ElevenLabs",
  "vendor": "ElevenLabs",
  "summary": "Characters used this billing period.",
  "status": "experimental",
  "documentation": "https://elevenlabs.io/docs/api-reference/user/subscription/get",
  "fallbackSymbol": "waveform",
  "tintHex": "#111827",
  "usagePageURL": "https://elevenlabs.io/app/subscription",
  "credentials": {
    "secret": { "label": "API key", "env": ["ELEVENLABS_API_KEY"] },
    "settings": []
  },
  "requests": [
    { "id": "subscription", "method": "GET",
      "url": "https://api.elevenlabs.io/v1/user/subscription",
      "headers": { "xi-api-key": "{{secret}}" } }
  ],
  "plan": { "path": "tier", "style": "capitalized" },
  "windows": [
    { "id": "characters", "title": "Characters", "kind": "monthly",
      "used": { "path": "character_count" }, "limit": { "path": "character_limit" },
      "resetsAt": { "path": "next_character_count_reset_unix", "format": "epochSeconds" },
      "note": "{{remaining}} of {{limit}} characters left" }
  ],
  "facts": []
}
```

Required: `schema`, `id`, `displayName`, `vendor`, `summary`, `status`, `documentation`,
`fallbackSymbol` (an SF Symbol name), `tintHex` (`#RRGGBB`), `credentials`, `requests` (one to
three), and at least one entry in `windows` or `facts`. Optional: `usagePageURL`, `plan`,
`selfHosted`.

### Credentials

- `secret`: `label` (what the user is asked for), `env` (environment variable names the command
  line reads, in order), optional `help` (one sentence: where to create the key and which kind).
  One secret per definition; a service whose endpoints need different keys is two definitions.
- `settings`: values that are not secret, each `{ "key", "label", "placeholder", "help",
  "required" }`. `key` is lower camel case and is what `{{setting:key}}` names.

### Requests

`{ "id", "method", "url", "headers", "body"?, "okStatuses"?, "capture"? }`

- `method` is `GET` or `POST`. `body` (POST only) is a JSON value sent as `application/json`; its
  strings are templates.
- **Hosts.** `url` starts with `https://` and a host written out in the definition. A placeholder
  may fill a path segment or a query value; it may never fill or change the scheme, the host or the
  port. A vendor with regional hosts gets one definition per host.
  A self-hosted gateway is the one exception: a definition with `"selfHosted": true` declares a
  required setting `baseURL` and its URLs start with `{{setting:baseURL}}`. The interpreter accepts
  only `https://…`, or `http://` for `localhost`, `127.0.0.1` and `[::1]`, and strips a trailing slash.
- **The secret** appears only in header values, as part of a template (`"Bearer {{secret}}"`,
  `"Token {{secret}}"`, or alone). It never appears in a URL or a body, and is sent only to the host
  of that request.
- `okStatuses` defaults to `[200]`.
- `capture`: `[{ "name", "path" }]` — values of this answer that a later request uses as
  `{{capture:name}}`. A capture that is missing makes the reading an invalid response.

### Templates

| Placeholder | Where | Value |
| --- | --- | --- |
| `{{secret}}` | header values | the API key |
| `{{setting:key}}` | URL path and query, body strings, `[key={{setting:key}}]` in a path | the setting, percent-encoded in a URL |
| `{{capture:name}}` | URL path and query, body strings | a captured value, percent-encoded in a URL |
| `{{time:ANCHOR:FORMAT}}` | URL query values, body strings | an instant derived from the current time |

`ANCHOR` is `now`, `startOfDayUTC`, `startOfMonthUTC` or `daysAgo(N)` (N a whole number, 1–366);
`FORMAT` is `epochSeconds`, `epochMilliseconds`, `rfc3339` (`2026-10-01T00:00:00Z`) or `date`
(`2026-10-01`). In a window's `note`: `{{used}}`, `{{limit}}`, `{{remaining}}` in compact form.

### Values

Wherever a number or a text is read from an answer, the source is an object:

```json
{ "from": "subscription", "path": "data.limits[type=TOKENS_LIMIT].percentage", "scale": 0.01, "negate": false, "aggregate": "sum" }
```

- `from` names the request; it defaults to the first one.
- `path`: dotted keys; `[n]` an array index; `[key=value]` the first array element whose field
  `key` has that value (a literal, or `{{setting:…}}`); `[*]` every element, allowed only together
  with `"aggregate": "sum"` (the numeric values found are added; none found means missing).
- JSON `null`, a missing key, an index out of range and a wrong type all mean **missing**. What
  missing does is decided by the field that uses the source.
- A number is a JSON number or a string that holds one (`"110.00"`). `scale` multiplies it
  (`0.01` turns cents into units); `negate` flips its sign; both are optional.
- `{ "literal": 10737418240 }` is a constant, for a limit the documentation states and the answer
  does not carry.

### Windows

`{ "id", "title", "group"?, "kind"?, "kindFrom"?, "periodSeconds"?, …numbers…, "resetsAt"?, "note"? }`

- **Numbers.** One of these combinations gives the used fraction: `used` + `limit`; `remaining` +
  `limit`; `percentUsed` or `percentRemaining` (0 to 100); `fractionUsed` or `fractionRemaining`
  (0 to 1). When the needed sources are missing, or `limit` is not above zero, the window is left
  out. The used fraction is clamped to 0…1; `{{remaining}}` is never below zero.
- **Kind.** `fiveHour`, `daily`, `weekly` or `monthly`, optional. `kindFrom` reads it from the
  answer: `{ "path": "data.limit_reset", "map": { "daily": "daily", "weekly": "weekly", "monthly": "monthly" } }`;
  a value that is missing or not in the map leaves the window without a kind.
- **Reset.** `{ "path", "format" }` with `format` one of `rfc3339`, `epochSeconds`,
  `epochMilliseconds`; or `{ "rule": "nextMidnightUTC" }` or `{ "rule": "startOfNextMonthUTC" }`;
  or absent. A reset that is missing, unparseable or not after the current time is no reset.
- **Duration**, in this order: `periodSeconds` when given; else by kind — `fiveHour` 18000, `daily`
  86400, `weekly` 604800, `monthly` the calendar month (UTC) that ends at the reset when there is
  one and 2592000 otherwise; no kind, no duration.
- `note` is optional text; a note whose placeholders cannot be filled is left out.

### Facts

`{ "label", "value", "style", "currency"?, "minus"? }` — `value` and `minus` are sources; `minus`
is subtracted from `value`. A fact whose `value` is missing is left out. Rendering is the same in
every language and locale:

| `style` | Rendering |
| --- | --- |
| `text` | the text as it is; a number without trailing zeros |
| `capitalized` | the text with its first letter in upper case |
| `number` | grouped with commas, at most two decimals, trailing zeros removed: `1,250.5` |
| `compact` | three significant digits and a unit letter: `950`, `1.2k`, `12.4k`, `310k`, `14.2M`, `1.39B`, `2.4T` |
| `currency` | symbol or code, grouped, exactly two decimals: `$1,250.75`, `€9.00`, `¥88.20`, `£3.10`, `BRL 12.00` |
| `percent` | a whole number and `%`: `64%` |
| `yesNo` | `Yes` or `No` for a JSON boolean |

`currency` (for the `currency` style) is a code (`"USD"`) or a source (`{ "path": "balance_infos[0].currency" }`);
`USD`, `EUR`, `CNY`, `JPY` and `GBP` have symbols (`$`, `€`, `¥`, `¥`, `£`), every other code is
printed followed by a space. A missing currency prints the number alone, in the `number` style.
Negative currency values put the minus sign before the symbol or code, for example `-$1.00` and
`-BRL 12.00`.

### Plan

`{ "from"?, "path", "style"? }` with `style` `text` (default) or `capitalized`. Optional; missing
means no plan name.

### Errors

Per request, first match wins: a transport failure → `network`; 401 or 403 → `needsAuthentication`
("Check the API key."); 429 → `rateLimited`, with `Retry-After` when present; 5xx → `network`; any
other status outside `okStatuses` → `unavailable`; a body that is not JSON → `invalidResponse`.
After all requests: no window and no fact → `invalidResponse`.

## Conformance cases

One file per case:

```json
{
  "description": "A typical month, 17 % of the characters used.",
  "now": "2026-10-12T15:00:00Z",
  "settings": {},
  "responses": {
    "subscription": { "status": 200, "body": { "tier": "creator", "character_count": 17231,
                      "character_limit": 100000, "next_character_count_reset_unix": 1793491200 } }
  },
  "expect": {
    "plan": "Creator",
    "windows": [
      { "id": "characters", "title": "Characters", "kind": "monthly", "usedFraction": 0.17231,
        "resetsAt": "2026-11-01T00:00:00Z", "durationSeconds": 2678400,
        "note": "82.8k of 100k characters left" }
    ],
    "facts": []
  }
}
```

- Each `responses` entry is either `{ "transportError": true }` or gives `status` as an integer
  from 100 through 599, optional `headers`, and either `body` (JSON) or `bodyText` (a string for
  answers that are not JSON).
- `expect` is a reading or `{ "error": "<name>", "retryAfterSeconds"? }` with a name from the
  errors above. `retryAfterSeconds`, when present, is allowed only with `rateLimited` and must be
  a finite JSON number from `0` through `604800` seconds inclusive. A reading expectation must
  include at least one of `plan`, `windows` or `facts`; `plan` is a string or `null`; each window lists `id`, `title`,
  `kind` (or `null`), `usedFraction` (compared to nine decimals), `resetsAt` (RFC 3339 or `null`),
  `durationSeconds` (or `null`) and `note` (or `null`), and optionally `group`; each fact is
  `{ "label", "value" }` with the rendered text. `windows` and `facts`, when present, must match in
  order and count; a key that is absent from `expect` is not compared.
- Optional `expectRequests`: the requests the interpreter must make, in order, each
  `{ "id", "method", "url", "headers", "body"? }` with the secret written as `<secret>`. Every
  definition has at least one case with it.
- Every definition has at least: a typical answer, an answer at or over the limit (where a limit
  exists), an authentication failure, and the oddest answer the documentation allows.
