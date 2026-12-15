# frozen_string_literal: true

module IsentTest
  # How each operationId of the spec is called through the SDK, with arguments as the contract scenarios give them:
  # path parameters by name (strings), the query and body with symbol keys, and request options.
  # Shared by the spec coverage test and the contract runner.
  OPERATIONS = {
    "emails.send" => ->(c, _p, _q, b, o) { c.emails.send(**b, request_options: o) },
    "emails.simulate" => ->(c, _p, _q, b, o) { c.emails.simulate(**b, request_options: o) },
    "emails.batch" => ->(c, _p, _q, b, o) { c.emails.batch(b, request_options: o) },
    "emails.list" => ->(c, _p, q, _b, o) { c.emails.list(**q, request_options: o) },
    "emails.get" => ->(c, p, _q, _b, o) { c.emails.get(p["id"], request_options: o) },
    "emails.update" => ->(c, p, _q, b, o) { c.emails.update(p["id"], **b, request_options: o) },
    "emails.cancel" => ->(c, p, _q, _b, o) { c.emails.cancel(p["id"], request_options: o) },
    "receivedEmails.list" => ->(c, _p, q, _b, o) { c.received_emails.list(**q, request_options: o) },
    "receivedEmails.get" => ->(c, p, _q, _b, o) { c.received_emails.get(p["id"], request_options: o) },
    "receivedEmails.attachments.download" => lambda { |c, p, _q, _b, o|
      c.received_emails.attachments.download(p["id"], p["attachment_id"], request_options: o)
    },
    "domains.list" => ->(c, _p, _q, _b, o) { c.domains.list(request_options: o) },
    "domains.create" => ->(c, _p, _q, b, o) { c.domains.create(**b, request_options: o) },
    "domains.get" => ->(c, p, _q, _b, o) { c.domains.get(p["id"], request_options: o) },
    "domains.update" => ->(c, p, _q, b, o) { c.domains.update(p["id"], **b, request_options: o) },
    "domains.delete" => ->(c, p, _q, _b, o) { c.domains.delete(p["id"], request_options: o) },
    "domains.verify" => ->(c, p, _q, _b, o) { c.domains.verify(p["id"], request_options: o) },
    "apiKeys.list" => ->(c, _p, _q, _b, o) { c.api_keys.list(request_options: o) },
    "apiKeys.create" => ->(c, _p, _q, b, o) { c.api_keys.create(**b, request_options: o) },
    "apiKeys.delete" => ->(c, p, _q, _b, o) { c.api_keys.delete(p["id"], request_options: o) },
    "contacts.list" => ->(c, _p, q, _b, o) { c.contacts.list(**q, request_options: o) },
    "contacts.create" => ->(c, _p, _q, b, o) { c.contacts.create(**b, request_options: o) },
    "contacts.get" => ->(c, p, _q, _b, o) { c.contacts.get(p["id"], request_options: o) },
    "contacts.update" => ->(c, p, _q, b, o) { c.contacts.update(p["id"], **b, request_options: o) },
    "contacts.delete" => ->(c, p, _q, _b, o) { c.contacts.delete(p["id"], request_options: o) },
    "contacts.topics.list" => ->(c, p, _q, _b, o) { c.contacts.topics.list(p["id"], request_options: o) },
    "contacts.topics.update" => ->(c, p, _q, b, o) { c.contacts.topics.update(p["id"], b, request_options: o) },
    "segments.list" => ->(c, _p, _q, _b, o) { c.segments.list(request_options: o) },
    "segments.create" => ->(c, _p, _q, b, o) { c.segments.create(**b, request_options: o) },
    "segments.get" => ->(c, p, _q, _b, o) { c.segments.get(p["id"], request_options: o) },
    "segments.update" => ->(c, p, _q, b, o) { c.segments.update(p["id"], **b, request_options: o) },
    "segments.delete" => ->(c, p, _q, _b, o) { c.segments.delete(p["id"], request_options: o) },
    "segments.contacts.add" => ->(c, p, _q, b, o) { c.segments.contacts.add(p["id"], **b, request_options: o) },
    "segments.contacts.remove" => lambda { |c, p, _q, _b, o|
      c.segments.contacts.remove(p["id"], p["contactId"], request_options: o)
    },
    "topics.list" => ->(c, _p, _q, _b, o) { c.topics.list(request_options: o) },
    "topics.create" => ->(c, _p, _q, b, o) { c.topics.create(**b, request_options: o) },
    "topics.get" => ->(c, p, _q, _b, o) { c.topics.get(p["id"], request_options: o) },
    "topics.update" => ->(c, p, _q, b, o) { c.topics.update(p["id"], **b, request_options: o) },
    "topics.delete" => ->(c, p, _q, _b, o) { c.topics.delete(p["id"], request_options: o) },
    "broadcasts.list" => ->(c, _p, q, _b, o) { c.broadcasts.list(**q, request_options: o) },
    "broadcasts.create" => ->(c, _p, _q, b, o) { c.broadcasts.create(**b, request_options: o) },
    "broadcasts.get" => ->(c, p, _q, _b, o) { c.broadcasts.get(p["id"], request_options: o) },
    "broadcasts.update" => ->(c, p, _q, b, o) { c.broadcasts.update(p["id"], **b, request_options: o) },
    "broadcasts.delete" => ->(c, p, _q, _b, o) { c.broadcasts.delete(p["id"], request_options: o) },
    "broadcasts.send" => ->(c, p, _q, b, o) { c.broadcasts.send(p["id"], **b, request_options: o) },
    "broadcasts.cancel" => ->(c, p, _q, _b, o) { c.broadcasts.cancel(p["id"], request_options: o) },
    "templates.list" => ->(c, _p, _q, _b, o) { c.templates.list(request_options: o) },
    "templates.create" => ->(c, _p, _q, b, o) { c.templates.create(**b, request_options: o) },
    "templates.get" => ->(c, p, _q, _b, o) { c.templates.get(p["id"], request_options: o) },
    "templates.update" => ->(c, p, _q, b, o) { c.templates.update(p["id"], **b, request_options: o) },
    "templates.delete" => ->(c, p, _q, _b, o) { c.templates.delete(p["id"], request_options: o) },
    "templates.publish" => ->(c, p, _q, _b, o) { c.templates.publish(p["id"], request_options: o) },
    "events.send" => ->(c, _p, _q, b, o) { c.events.send(**b, request_options: o) },
    "webhooks.list" => ->(c, _p, _q, _b, o) { c.webhooks.list(request_options: o) },
    "webhooks.create" => ->(c, _p, _q, b, o) { c.webhooks.create(**b, request_options: o) },
    "webhooks.get" => ->(c, p, _q, _b, o) { c.webhooks.get(p["id"], request_options: o) },
    "webhooks.update" => ->(c, p, _q, b, o) { c.webhooks.update(p["id"], **b, request_options: o) },
    "webhooks.delete" => ->(c, p, _q, _b, o) { c.webhooks.delete(p["id"], request_options: o) },
    "webhooks.rotateSecret" => ->(c, p, _q, _b, o) { c.webhooks.rotate_secret(p["id"], request_options: o) },
    "webhooks.test" => ->(c, p, _q, b, o) { c.webhooks.test(p["id"], **b, request_options: o) },
    "webhooks.deliveries.list" => ->(c, p, q, _b, o) { c.webhooks.deliveries.list(p["id"], **q, request_options: o) },
    "webhooks.deliveries.replay" => lambda { |c, p, _q, _b, o|
      c.webhooks.deliveries.replay(p["id"], p["deliveryId"], request_options: o)
    },
    "suppressions.list" => ->(c, _p, q, _b, o) { c.suppressions.list(**q, request_options: o) },
    "suppressions.create" => ->(c, _p, _q, b, o) { c.suppressions.create(**b, request_options: o) },
    "suppressions.delete" => ->(c, p, _q, _b, o) { c.suppressions.delete(p["email"], request_options: o) }
  }.freeze

  # The auto-paginating call of each paginated operation (x-isent-pagination).
  PAGINATED = {
    "emails.list" => ->(c, _p, q, o) { c.emails.iterate(**q, request_options: o) },
    "receivedEmails.list" => ->(c, _p, q, o) { c.received_emails.iterate(**q, request_options: o) },
    "contacts.list" => ->(c, _p, q, o) { c.contacts.iterate(**q, request_options: o) },
    "broadcasts.list" => ->(c, _p, q, o) { c.broadcasts.iterate(**q, request_options: o) },
    "suppressions.list" => ->(c, _p, q, o) { c.suppressions.iterate(**q, request_options: o) },
    "webhooks.deliveries.list" => ->(c, p, q, o) { c.webhooks.deliveries.iterate(p["id"], **q, request_options: o) }
  }.freeze

  module_function

  # Wire JSON (string keys) to SDK input (symbol keys), leaving the values at `keep` paths (dot-separated, `*` for
  # any item) as they are: the caller's own data.
  def symbolize(value, keep = [])
    convert(value, keep.map { |path| path.split(".") })
  end

  def convert(value, patterns)
    case value
    when Array
      kept, rest = descend(patterns, nil)
      value.map { |item| kept ? item : convert(item, rest) }
    when Hash
      value.to_h do |key, item|
        kept, rest = descend(patterns, key.to_s)
        [key.to_sym, kept ? item : convert(item, rest)]
      end
    else value
    end
  end

  def descend(patterns, segment)
    kept = false
    rest = []
    patterns.each do |pattern|
      next unless ["*", segment].include?(pattern.first)

      pattern.size == 1 ? kept = true : rest << pattern.drop(1)
    end
    [kept, rest]
  end

  # The repository's shared files.
  ROOT = File.expand_path("../..", __dir__)

  def spec
    @spec ||= JSON.parse(File.read(File.join(ROOT, "openapi", "isent.openapi.json")))
  end

  def contract_file(name)
    JSON.parse(File.read(File.join(ROOT, "tests", "contract", name)))
  end
end
