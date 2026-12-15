# isent for Ruby

The official Ruby SDK for the [isent](https://isent.dev) email API.

- Ruby 3.2 or later; no runtime dependencies (Net::HTTP, JSON and OpenSSL from the standard library).
- Every API operation, with keyword arguments in and objects out.
- Safe retries, automatic idempotency keys, lazy pagination, attachment helpers.
- Webhook verification (Standard Webhooks) with typed events.
- An ActionMailer delivery method: `config.action_mailer.delivery_method = :isent`.
- RBS signatures in `sig/`.

## Install

```ruby
# Gemfile
gem "isent"
```

## Quickstart

```ruby
require "isent"

client = Isent::Client.new(api_key: ENV.fetch("ISENT_API_KEY"))

email = client.emails.send(
  from: "Acme <hello@mail.acme.com>",
  to: "amira@example.com",
  subject: "Welcome to Acme",
  html: "<p>Thanks for signing up.</p>"
)
email.id # => "em_..."
```

`Isent::Client.new` without `api_key:` reads the `ISENT_API_KEY` environment variable, and raises
`Isent::MissingApiKeyError` when neither is set.

### Options

```ruby
Isent::Client.new(
  api_key: "is_live_...",   # default ENV["ISENT_API_KEY"]
  base_url: "https://...",  # default ENV["ISENT_BASE_URL"], else https://api.isent.dev/v1
  timeout: 30,              # seconds per attempt (connect, write and read each); default 30
  max_retries: 2,           # default 2
  headers: { "X-Team" => "growth" } # sent with every request
)
```

A client holds no per-request state: create one and share it between threads.

### Resources

Every operation of the API reference is a method, named after it in snake_case. Path parameters are positional;
everything else is a keyword argument named as in the API:

| Resource | Methods |
|---|---|
| `client.emails` | `send`, `simulate`, `batch`, `list`, `iterate`, `get`, `update`, `cancel` |
| `client.received_emails` | `list`, `iterate`, `get`, `attachments.download` |
| `client.domains` | `list`, `create`, `get`, `update`, `delete`, `verify` |
| `client.api_keys` | `list`, `create`, `delete` |
| `client.contacts` | `list`, `iterate`, `create`, `get`, `update`, `delete`; `contacts.topics.list`, `contacts.topics.update` |
| `client.segments` | `list`, `create`, `get`, `update`, `delete`; `segments.contacts.add`, `segments.contacts.remove` |
| `client.topics` | `list`, `create`, `get`, `update`, `delete` |
| `client.broadcasts` | `list`, `iterate`, `create`, `get`, `update`, `delete`, `send`, `cancel` |
| `client.templates` | `list`, `create`, `get`, `update`, `delete`, `publish` |
| `client.events` | `send` |
| `client.webhooks` | `list`, `create`, `get`, `update`, `delete`, `rotate_secret`, `verify`; `webhooks.deliveries.list`, `webhooks.deliveries.iterate`, `webhooks.deliveries.replay` |
| `client.suppressions` | `list`, `iterate`, `create`, `delete` |

```ruby
domain = client.domains.create(name: "mail.acme.com", open_tracking: true)
client.contacts.update("amira@example.com", last_name: nil, properties: { "plan" => "pro" })
client.contacts.topics.update("con_123", [{ id: "top_news", subscribed: false }])
client.broadcasts.send("bc_123", scheduled_at: Time.now + 3600)
```

- A keyword the operation does not take raises `ArgumentError`, like a misspelled keyword would.
- `nil` is sent as JSON `null` (to clear a field); leave a keyword out to leave the field alone.
- Times and dates are sent as ISO 8601.
- Your own data is sent and returned exactly as given: contact `properties`, email `headers`, template
  `variables`, segment `filter` and event `payload` keep their keys, and come back as Hashes with string keys.

Every method also takes `request_options:`, for this call only:

```ruby
client.domains.list(request_options: { timeout: 5, max_retries: 0, headers: { "X-Trace" => "abc" } })
```

### `send`

`emails.send`, `events.send` and `broadcasts.send` are the API's operations, named as in every isent SDK, so they
shadow `Object#send` on those three resource objects. Reflection keeps working: `__send__` and `public_send` are
untouched, and a call with a method name (`client.emails.send(:list)`) is forwarded to `__send__`. If you prefer a
name that shadows nothing, `send_email`, `send_event` and `send_broadcast` are the same methods.

`broadcasts.send` takes the broadcast id. rubocop-performance's `Performance/StringIdentifierArgument` rewrites
`broadcasts.send("bc_123")` to `broadcasts.send(:bc_123)`; that still sends the broadcast, since a Symbol that is not a
method name is taken as the id.

## Sandbox previews

Use a test-mode key without a domain restriction to preview a message and an unsigned sample webhook event.
Provide `text`, `html` or both. The sandbox stores no message and sends no email or webhook.

```ruby
sample = client.emails.simulate(
  from: "hello@example.com", to: "reader@example.com",
  subject: "Welcome", text: "Thanks for joining!", event: "email.delivered"
)
sample.preview.text
sample.event.data
```

## Received email

Filter messages by `recipient`, `domain_id` or `query`. Fetch a message by id for its text, HTML, headers and attachment
metadata. Downloads return a binary String with the HTTP headers on `last_response`.

```ruby
inbox = client.received_emails
inbox.list(recipient: "replies@example.com", limit: 10).each do |summary|
  email = inbox.get(summary.id)
  email.attachments.select(&:available?).each do |file|
    bytes = inbox.attachments.download(email.id, file.id)
    puts bytes.bytesize
  end
end
```

Treat message bodies, file names and attachments as untrusted input.

## Results

JSON methods return objects with a method per field and hash access, and support pattern matching:

```ruby
domain = client.domains.get("dom_123")
domain.name               # => "mail.acme.com"
domain[:status]           # => "verified"
domain.open_tracking?     # => true
domain.records.first.type # => "TXT"
domain.to_h               # => { object: "domain", id: "dom_123", ... }

case client.emails.get("em_123")
in { status: "bounced", to: [address, *] } then suppress(address)
in { status: "delivered" } then nil
end
```

The HTTP answer is on `last_response`:

```ruby
email = client.emails.send(**params)
email.last_response.status                # => 200
email.last_response.idempotent_replayed?  # => false
email.last_response.rate_limit.remaining  # => 9
email.last_response.headers["ratelimit-reset"]
email.last_response.request_id
```

Secrets stay out of `inspect`, `to_s`, `p` and `pp` (so out of logs and consoles): the client never shows its API key
or headers, and a new key's `token` (`api_keys.create`) and a webhook's `signing_secret` (`webhooks.create`,
`webhooks.rotate_secret`) show as `"[FILTERED]"`. The accessor, `[]`, `to_h` and `to_json` return the real value.

## Errors

Every failure raises an `Isent::Error`. Branch on its class or `name`, not on the message:

```ruby
begin
  client.emails.send(**params)
rescue Isent::RateLimitError => e
  retry_later(e.headers["retry-after"])
rescue Isent::UnprocessableEntityError => e
  log(e.name, e.message) # "invalid_from_address", "Verify the domain mail.acme.com first."
rescue Isent::ConnectionError => e
  # network_error or timeout (Isent::TimeoutError): nothing was answered
end
```

Each error has:

- `name`: the API's error name (`validation_error`, `invalid_from_address`, `daily_quota_exceeded`, ...; a name this
  version does not know yet is kept as is), or one of the client's: `missing_api_key`, `network_error`, `timeout`,
  `invalid_attachment` and `unknown_error` (an answer that is not the API's JSON error body);
- `status_code`: the HTTP status, or `nil` when no response arrived;
- `request_id`: the request id from the response headers, for support;
- `headers`: the response headers (lowercased), empty when no response arrived;
- `message`.

An id that is empty, `.` or `..` raises `ArgumentError` and nothing is sent: once the URL is normalised it would
reach another endpoint. The client never follows a redirect (the API key would go along): a 3xx answer is an
error with that status.

```
Isent::Error
├── Isent::MissingApiKeyError
├── Isent::ConnectionError (network_error)
│   └── Isent::TimeoutError (timeout)
├── Isent::InvalidAttachmentError
├── Isent::WebhookVerificationError
└── Isent::APIError
    ├── Isent::ClientError (4xx): BadRequestError 400, AuthenticationError 401, PermissionDeniedError 403,
    │   NotFoundError 404, ConflictError 409, PayloadTooLargeError 413, UnprocessableEntityError 422,
    │   RateLimitError 429
    └── Isent::ServerError (5xx)
```

## Retries and timeouts

Requests that are safe to repeat are retried, up to `max_retries` (default 2) times:

- `GET` requests, and the sends that carry an idempotency key (`emails.send`, `emails.batch`, `events.send`);
- on `429`, `5xx` (except `501`), network errors and timeouts;
- after `retry-after` when the API sends it, in seconds or as an HTTP date (a wait over 60 s is not waited for: the
  error is raised), otherwise after an exponential backoff with full jitter (0.5 s, 1 s, 2 s, ..., capped at 8 s).

Other requests are sent once. Each attempt has `timeout` seconds (default 30) to connect, to send and to read.

## Idempotency

`emails.send`, `emails.batch` and `events.send` always carry an `Idempotency-Key` (a UUID v7 by default), reused on
every retry, so a retried send is sent once. To make a retry from your side safe too (a job queue, a later process),
pass your own key:

```ruby
email = client.emails.send(**receipt, request_options: { idempotency_key: "receipt-#{order.id}" })
email.last_response.idempotent_replayed? # true when the API answered with the first response again
```

A key can also come as an `Idempotency-Key` header in that call's `request_options: { headers: ... }`. A blank key
counts as none: a UUID v7 is sent instead. An `Idempotency-Key` in the client's `headers:` is never used for these
three operations (one fixed key would turn every later send into a replay of the first), and the key is sent once.
No other operation sends an `Idempotency-Key`, and one in the client's `headers:` is never sent.

## Pagination

`list` returns one page (`data`, `has_more?`; the page is Enumerable over its items). `iterate` takes the same
keywords and returns a lazy Enumerator over every item, fetching pages (`after` = the last id) only as you go:

```ruby
page = client.emails.list(limit: 50)
page.has_more? # => true

client.contacts.iterate(segment_id: "seg_123").each do |contact|
  sync(contact)
end

client.suppressions.iterate(reason: "bounce").first(500)
client.webhooks.deliveries.iterate("wh_123").select { |d| d.status == "failed" }.first(10)
```

Use `iterate` for sent and received emails, contacts, broadcasts, suppressions and webhook deliveries.

## Attachments

```ruby
client.emails.send(
  from: "Acme <billing@mail.acme.com>",
  to: "amira@example.com",
  subject: "Your invoice",
  text: "Attached.",
  html: '<img src="cid:logo" alt="Acme"><p>Your invoice is attached.</p>',
  attachments: [
    { path: "invoices/2026-12.pdf" },                                   # read from disk
    { url: "https://files.acme.com/terms.pdf" },                        # downloaded when sent
    { io: params[:file] },                                              # an IO, Tempfile or uploaded file
    { bytes: csv, filename: "report.csv", content_type: "text/csv" },   # raw bytes
    { content: "aGVsbG8=", filename: "hello.txt" },                     # already base64
    Isent::Attachment.from_path("logo.png", content_type: "image/png", content_id: "logo")
  ]
)
```

Set `content_id:` on any attachment hash or helper to embed a file inline. Use a unique ID per message, 1–78
characters with an optional `@domain` suffix. Pass the bare ID without angle brackets or `cid:`. Use the `cid:`
prefix in the HTML reference. Sent attachment metadata includes `content_id` when supplied.
Batch sends do not accept attachments.

The filename defaults to the file's name, the uploaded file's `original_filename` or the URL's last segment; the
content type to the uploaded file's or the download's. URLs are fetched within the call's timeout, following up to 10
redirects to http or https (never from https to http), and a download stops past 3 MB, the API's limit for the
attachments of one email. Problems raise `Isent::InvalidAttachmentError` before anything is sent (a download that
takes too long raises `Isent::TimeoutError`).

## Webhooks

`Isent::Webhooks.verify` checks a webhook request (Standard Webhooks: the `webhook-id`, `webhook-timestamp` and
`webhook-signature` headers, HMAC-SHA256, 5 minutes of tolerance) and returns the event as a typed object:
`Isent::Models::EmailDeliveredEvent`, `EmailBouncedEvent`, `DomainCreatedEvent`, `ContactUpdatedEvent`, ... (one class
per event type, all 17). Pass the raw body, exactly as received.

### Rails

```ruby
class IsentWebhooksController < ActionController::API
  def create
    event = Isent::Webhooks.verify(
      payload: request.raw_post,
      headers: request.headers,
      secret: Rails.application.credentials.isent_webhook_secret # whsec_...
    )

    case event
    when Isent::Models::EmailBouncedEvent then Suppression.record(event.data.to, event.data.event.bounce_type)
    when Isent::Models::ContactUpdatedEvent then Contact.sync(event.data)
    end
    head :ok
  rescue Isent::WebhookVerificationError => e
    Rails.logger.warn("isent webhook rejected: #{e.reason}")
    head :bad_request
  end
end
```

### Sinatra or Rack

```ruby
post "/webhooks/isent" do
  event = Isent::Webhooks.verify(payload: request.body.read, headers: request.env, secret: ENV.fetch("ISENT_WEBHOOK_SECRET"))
  handle(event)
  200
rescue Isent::WebhookVerificationError
  400
end
```

`headers:` takes a Hash in any letter case, a Rack env or Rails' `request.headers`. A failure raises
`Isent::WebhookVerificationError` with a `reason`: `missing_headers`, `invalid_timestamp`, `timestamp_too_old`,
`timestamp_too_new`, `invalid_secret`, `invalid_signature` or `invalid_payload`. `tolerance:` changes the 300 s window.

To test your handler, sign a payload yourself:

```ruby
headers = Isent::Webhooks.headers_for(id: "msg_test", payload: body, secret: secret)
# or: Isent::Webhooks.sign(id:, timestamp:, payload:, secret:) # => "v1,..."
```

## ActionMailer

With Rails, `require "isent"` (Bundler does it) registers an `:isent` delivery method:

```ruby
# config/environments/production.rb
config.action_mailer.delivery_method = :isent
config.action_mailer.isent_settings = { api_key: Rails.application.credentials.isent_api_key }
```

Settings take every client option (`api_key`, `base_url`, `timeout`, `max_retries`, `headers`); without `api_key`
the `ISENT_API_KEY` environment variable is used. `return_response: true` makes `deliver!` return the
`SendEmailResponse`. If `isent` is loaded before Rails, add `require "isent/railtie"`.

The adapter sends from, to, cc, bcc, reply-to, subject, HTML and text parts, attachments and custom headers.
Use `attachments.inline["logo.png"]` in the mailer and `attachments["logo.png"].url` in the HTML template.
The adapter sends the matching content ID only for inline files.

Three headers control delivery and stay out of the message.

```ruby
class WelcomeMailer < ApplicationMailer
  def welcome(user)
    headers["X-Isent-Tags"] = "category=welcome, plan=#{user.plan}"
    headers["X-Isent-Scheduled-At"] = "in 1 hour"
    headers["X-Isent-Idempotency-Key"] = "welcome-#{user.id}"
    mail(to: user.email, subject: "Welcome to Acme")
  end
end
```

After sending, the email's id is on the message: `message.header["X-Isent-Email-Id"].value`. Without Rails, the
`mail` gem takes the same class: `Mail.defaults { delivery_method Isent::DeliveryMethod, api_key: "..." }`.

## Types

`sig/` has RBS signatures for the whole public API: the client, every resource method with its keywords, and every
model's fields. Steep and other RBS tools pick them up from the gem.

## Development

```sh
bundle install
bundle exec rake               # RuboCop, RBS validation, the unit tests under the RBS runtime checker, unit tests with coverage
bundle exec rake contract      # the shared scenarios in tests/contract against a Prism mock (starts tests/contract/prism/node_modules/.bin/prism)
ISENT_CONTRACT_URL=http://127.0.0.1:4010 bundle exec rake contract  # against a mock you started
```

The unit tests also read `openapi/isent.openapi.json` and fail when an operation, a parameter or a schema property is
not implemented, and verify the shared webhook vectors in `tests/contract/webhook-vectors.json`.

## License

MIT
