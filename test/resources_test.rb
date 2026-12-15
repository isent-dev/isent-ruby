# frozen_string_literal: true

require "test_helper"

# Every resource method: the HTTP method, path, query and body it sends, and the model it returns.
class ResourcesTest < IsentTest::Case
  EMAIL = { from: "Acme <hello@mail.acme.com>", to: "amira@example.com", subject: "Hi", html: "<p>Hi</p>" }.freeze
  # EMAIL as sent: one address in a recipient field goes as an array.
  SENT = EMAIL.merge(to: [EMAIL[:to]]).freeze

  # [name, call, method, path, query, body, model]
  CASES = [
    ["emails.send", ->(c) { c.emails.send(**EMAIL, tags: [{ name: "a", value: "b" }]) },
     :post, "/emails", {}, SENT.merge(tags: [{ name: "a", value: "b" }]), Isent::Models::SendEmailResponse],
    ["emails.send_email", ->(c) { c.emails.send_email(**EMAIL) },
     :post, "/emails", {}, SENT, Isent::Models::SendEmailResponse],
    ["events.send_event", ->(c) { c.events.send_event(event: "a.b") },
     :post, "/events", {}, { event: "a.b" }, Isent::Models::EventAccepted],
    ["emails.simulate", ->(c) { c.emails.simulate(**EMAIL, event: "email.delivered") },
     :post, "/sandbox/emails", {}, EMAIL.merge(event: "email.delivered"), Isent::Models::SandboxEmail],
    ["emails.batch", ->(c) { c.emails.batch([EMAIL, EMAIL.merge(to: "zoe@example.com")]) },
     :post, "/emails/batch", {}, [SENT, SENT.merge(to: ["zoe@example.com"])], Isent::Models::SendBatchResponse],
    ["emails.list", ->(c) { c.emails.list(limit: 10, after: "em_1") },
     :get, "/emails", { "limit" => "10", "after" => "em_1" }, nil, Isent::Models::EmailList],
    ["emails.get", ->(c) { c.emails.get("em_1") }, :get, "/emails/em_1", {}, nil, Isent::Models::EmailDetail],
    ["emails.update", ->(c) { c.emails.update("em_1", scheduled_at: "in 1 hour") },
     :patch, "/emails/em_1", {}, { scheduled_at: "in 1 hour" }, Isent::Models::Email],
    ["emails.cancel", ->(c) { c.emails.cancel("em_1") }, :post, "/emails/em_1/cancel", {}, nil, Isent::Models::Email],
    ["receivedEmails.list", ->(c) { c.received_emails.list(limit: 3, after: "em_1") },
     :get, "/received-emails", { "limit" => "3", "after" => "em_1" }, nil, Isent::Models::ReceivedEmailList],
    ["receivedEmails.get", ->(c) { c.received_emails.get("em_1") },
     :get, "/received-emails/em_1", {}, nil, Isent::Models::ReceivedEmailDetail],
    ["receivedEmails.attachments.download", ->(c) { c.received_emails.attachments.download("em_1", "att_1") },
     :get, "/received-emails/em_1/attachments/att_1", {}, nil, Isent::Models::AttachmentDownload],
    ["domains.list", ->(c) { c.domains.list }, :get, "/domains", {}, nil, Isent::Models::DomainList],
    ["domains.create",
     ->(c) { c.domains.create(name: "mail.acme.com", region: "us-east-1", open_tracking: true, tls: "opportunistic") },
     :post, "/domains", {}, { name: "mail.acme.com", region: "us-east-1", open_tracking: true, tls: "opportunistic" },
     Isent::Models::Domain],
    ["domains.get", ->(c) { c.domains.get("dom_1") }, :get, "/domains/dom_1", {}, nil, Isent::Models::Domain],
    ["domains.update", ->(c) { c.domains.update("dom_1", tls: "enforced", dedicated_ip_id: nil) },
     :patch, "/domains/dom_1", {}, { tls: "enforced", dedicated_ip_id: nil }, Isent::Models::Domain],
    ["domains.delete", ->(c) { c.domains.delete("dom_1") },
     :delete, "/domains/dom_1", {}, nil, Isent::Models::DeletedObject],
    ["domains.verify", ->(c) { c.domains.verify("dom_1") },
     :post, "/domains/dom_1/verify", {}, nil, Isent::Models::Domain],
    ["apiKeys.list", ->(c) { c.api_keys.list }, :get, "/api-keys", {}, nil, Isent::Models::ApiKeyList],
    ["apiKeys.create", ->(c) { c.api_keys.create(name: "CI", permission: "sending_access", mode: "test") },
     :post, "/api-keys", {}, { name: "CI", permission: "sending_access", mode: "test" }, Isent::Models::ApiKeyCreated],
    ["apiKeys.delete", ->(c) { c.api_keys.delete("key_1") },
     :delete, "/api-keys/key_1", {}, nil, Isent::Models::DeletedObject],
    ["contacts.list", ->(c) { c.contacts.list(search: "amira", segment_id: "seg_1", limit: 5) },
     :get, "/contacts", { "search" => "amira", "segment_id" => "seg_1", "limit" => "5" }, nil,
     Isent::Models::ContactList],
    ["contacts.create", ->(c) { c.contacts.create(email: "amira@example.com", properties: { "planTier" => "pro" }) },
     :post, "/contacts", {}, { email: "amira@example.com", properties: { planTier: "pro" } }, Isent::Models::Contact],
    ["contacts.get", ->(c) { c.contacts.get("amira+news@example.com") },
     :get, "/contacts/amira+news@example.com", {}, nil, Isent::Models::Contact],
    ["contacts.update", ->(c) { c.contacts.update("con_1", last_name: nil, unsubscribed: true) },
     :patch, "/contacts/con_1", {}, { last_name: nil, unsubscribed: true }, Isent::Models::Contact],
    ["contacts.delete", ->(c) { c.contacts.delete("con_1") },
     :delete, "/contacts/con_1", {}, nil, Isent::Models::DeletedObject],
    ["contacts.topics.list", ->(c) { c.contacts.topics.list("con_1") },
     :get, "/contacts/con_1/topics", {}, nil, Isent::Models::ContactTopicList],
    ["contacts.topics.update", ->(c) { c.contacts.topics.update("con_1", [{ id: "top_1", subscribed: false }]) },
     :patch, "/contacts/con_1/topics", {}, [{ id: "top_1", subscribed: false }], Isent::Models::ContactTopicList],
    ["segments.list", ->(c) { c.segments.list }, :get, "/segments", {}, nil, Isent::Models::SegmentList],
    ["segments.create", ->(c) { c.segments.create(name: "VIP", filter: { "all" => [] }) },
     :post, "/segments", {}, { name: "VIP", filter: { all: [] } }, Isent::Models::Segment],
    ["segments.get", ->(c) { c.segments.get("seg_1") }, :get, "/segments/seg_1", {}, nil, Isent::Models::Segment],
    ["segments.update", ->(c) { c.segments.update("seg_1", filter: nil) },
     :patch, "/segments/seg_1", {}, { filter: nil }, Isent::Models::Segment],
    ["segments.delete", ->(c) { c.segments.delete("seg_1") },
     :delete, "/segments/seg_1", {}, nil, Isent::Models::DeletedObject],
    ["segments.contacts.add", ->(c) { c.segments.contacts.add("seg_1", contact_ids: ["con_1"], emails: ["z@x.io"]) },
     :post, "/segments/seg_1/contacts", {}, { contact_ids: ["con_1"], emails: ["z@x.io"] },
     Isent::Models::SegmentContactsAdded],
    ["segments.contacts.remove", ->(c) { c.segments.contacts.remove("seg_1", "con_1") },
     :delete, "/segments/seg_1/contacts/con_1", {}, nil, Isent::Models::SegmentContactRemoved],
    ["topics.list", ->(c) { c.topics.list }, :get, "/topics", {}, nil, Isent::Models::TopicList],
    ["topics.create", ->(c) { c.topics.create(name: "News", default_subscription: "opt_in", visibility: "public") },
     :post, "/topics", {}, { name: "News", default_subscription: "opt_in", visibility: "public" },
     Isent::Models::Topic],
    ["topics.get", ->(c) { c.topics.get("top_1") }, :get, "/topics/top_1", {}, nil, Isent::Models::Topic],
    ["topics.update", ->(c) { c.topics.update("top_1", description: nil) },
     :patch, "/topics/top_1", {}, { description: nil }, Isent::Models::Topic],
    ["topics.delete", ->(c) { c.topics.delete("top_1") },
     :delete, "/topics/top_1", {}, nil, Isent::Models::DeletedObject],
    ["broadcasts.list", ->(c) { c.broadcasts.list(limit: 3) },
     :get, "/broadcasts", { "limit" => "3" }, nil, Isent::Models::BroadcastList],
    ["broadcasts.create", ->(c) { c.broadcasts.create(name: "Launch", segment_id: nil, subject: "We launched") },
     :post, "/broadcasts", {}, { name: "Launch", segment_id: nil, subject: "We launched" }, Isent::Models::Broadcast],
    ["broadcasts.get", ->(c) { c.broadcasts.get("bc_1") }, :get, "/broadcasts/bc_1", {}, nil, Isent::Models::Broadcast],
    ["broadcasts.update", ->(c) { c.broadcasts.update("bc_1", preview_text: "Big news") },
     :patch, "/broadcasts/bc_1", {}, { preview_text: "Big news" }, Isent::Models::Broadcast],
    ["broadcasts.delete", ->(c) { c.broadcasts.delete("bc_1") },
     :delete, "/broadcasts/bc_1", {}, nil, Isent::Models::DeletedObject],
    ["broadcasts.send", ->(c) { c.broadcasts.send("bc_1", scheduled_at: "in 1 hour") },
     :post, "/broadcasts/bc_1/send", {}, { scheduled_at: "in 1 hour" }, Isent::Models::Broadcast],
    ["broadcasts.send now", ->(c) { c.broadcasts.send_broadcast("bc_1") },
     :post, "/broadcasts/bc_1/send", {}, {}, Isent::Models::Broadcast],
    ["broadcasts.send with a Symbol id", ->(c) { c.broadcasts.send(:bc_1) },
     :post, "/broadcasts/bc_1/send", {}, {}, Isent::Models::Broadcast],
    ["broadcasts.cancel", ->(c) { c.broadcasts.cancel("bc_1") },
     :post, "/broadcasts/bc_1/cancel", {}, nil, Isent::Models::Broadcast],
    ["templates.list", ->(c) { c.templates.list }, :get, "/templates", {}, nil, Isent::Models::TemplateList],
    ["templates.create", ->(c) { c.templates.create(name: "W", alias: "w", variables: [{ key: "v", type: "url" }]) },
     :post, "/templates", {}, { name: "W", alias: "w", variables: [{ key: "v", type: "url" }] }, Isent::Models::Template],
    ["templates.get", ->(c) { c.templates.get("welcome") }, :get, "/templates/welcome", {}, nil, Isent::Models::Template],
    ["templates.update", ->(c) { c.templates.update("welcome", reply_to: nil, text: "Hi") },
     :patch, "/templates/welcome", {}, { reply_to: nil, text: "Hi" }, Isent::Models::Template],
    ["templates.delete", ->(c) { c.templates.delete("welcome") },
     :delete, "/templates/welcome", {}, nil, Isent::Models::DeletedObject],
    ["templates.publish", ->(c) { c.templates.publish("welcome") },
     :post, "/templates/welcome/publish", {}, nil, Isent::Models::Template],
    ["events.send", ->(c) { c.events.send(event: "order.paid", email: "a@x.io", payload: { "order_id" => "o_1" }) },
     :post, "/events", {}, { event: "order.paid", email: "a@x.io", payload: { order_id: "o_1" } },
     Isent::Models::EventAccepted],
    ["webhooks.list", ->(c) { c.webhooks.list }, :get, "/webhooks", {}, nil, Isent::Models::WebhookList],
    ["webhooks.create", ->(c) { c.webhooks.create(url: "https://acme.com/hooks", events: ["email.bounced"]) },
     :post, "/webhooks", {}, { url: "https://acme.com/hooks", events: ["email.bounced"] },
     Isent::Models::WebhookWithSecret],
    ["webhooks.get", ->(c) { c.webhooks.get("wh_1") }, :get, "/webhooks/wh_1", {}, nil, Isent::Models::Webhook],
    ["webhooks.update", ->(c) { c.webhooks.update("wh_1", status: "disabled") },
     :patch, "/webhooks/wh_1", {}, { status: "disabled" }, Isent::Models::Webhook],
    ["webhooks.delete", ->(c) { c.webhooks.delete("wh_1") },
     :delete, "/webhooks/wh_1", {}, nil, Isent::Models::DeletedObject],
    ["webhooks.rotateSecret", ->(c) { c.webhooks.rotate_secret("wh_1") },
     :post, "/webhooks/wh_1/rotate-secret", {}, nil, Isent::Models::WebhookWithSecret],
    ["webhooks.test", ->(c) { c.webhooks.test("wh_1", event: "email.sent") },
     :post, "/webhooks/wh_1/test", {}, { event: "email.sent" }, Isent::Models::WebhookDelivery],
    ["webhooks.test default", ->(c) { c.webhooks.test("wh_1") },
     :post, "/webhooks/wh_1/test", {}, {}, Isent::Models::WebhookDelivery],
    ["webhooks.deliveries.list", ->(c) { c.webhooks.deliveries.list("wh_1", limit: 2) },
     :get, "/webhooks/wh_1/deliveries", { "limit" => "2" }, nil, Isent::Models::WebhookDeliveryList],
    ["webhooks.deliveries.replay", ->(c) { c.webhooks.deliveries.replay("wh_1", "del_1") },
     :post, "/webhooks/wh_1/deliveries/del_1/replay", {}, nil, Isent::Models::WebhookDelivery],
    ["suppressions.list", ->(c) { c.suppressions.list(reason: "bounce", search: "x") },
     :get, "/suppressions", { "reason" => "bounce", "search" => "x" }, nil, Isent::Models::SuppressionList],
    ["suppressions.create", ->(c) { c.suppressions.create(email: "z@x.io", detail: "Asked by phone") },
     :post, "/suppressions", {}, { email: "z@x.io", detail: "Asked by phone" }, Isent::Models::Suppression],
    ["suppressions.delete", ->(c) { c.suppressions.delete("z@x.io") },
     :delete, "/suppressions/z@x.io", {}, nil, Isent::Models::DeletedSuppression]
  ].freeze

  CASES.each do |name, call, method, path, query, body, model|
    define_method("test_#{name.tr(".", "_").tr(" ", "_")}") do
      transport = IsentTest::RecordingTransport.new do |**|
        Isent::Transport::Result.new(status: 200, headers: { "x-request-id" => "req_1" }, body: '{"id":"x"}')
      end
      result = call.call(client(transport: transport))

      exchange = transport.last

      assert_equal 1, transport.exchanges.size
      assert_equal method, exchange.verb
      assert_equal "/v1#{path}", exchange.path
      assert_equal query, exchange.query
      if body.nil?
        assert_nil exchange.body
        refute exchange.headers.key?("content-type")
      else
        assert_equal JSON.parse(JSON.generate(body)), exchange.json
        assert_equal "application/json", exchange.headers["content-type"]
      end

      assert_instance_of model, result
      assert_equal "req_1", result.last_response.request_id
    end
  end

  def test_every_operation_has_a_case
    ids = IsentTest::OPERATIONS.keys
    tested = CASES.map { |name, *| name.split.first }.uniq

    assert_empty ids - tested
  end

  def test_unknown_and_missing_keywords_raise_argument_errors
    skip_outside_signatures
    c = client
    error = assert_raises(ArgumentError) { c.domains.create(name: "a.io", nmae: "typo") }
    assert_match(/unknown keyword: :nmae/, error.message)
    error = assert_raises(ArgumentError) { c.domains.create(region: "us-east-1") }
    assert_match(/missing keyword: :name/, error.message)
    assert_raises(ArgumentError) { c.emails.list(page: 2) }
    assert_raises(ArgumentError) { c.emails.batch([EMAIL.merge(subjcet: "x")]) }
    assert_raises(ArgumentError) { c.emails.batch("nope") }
    assert_raises(ArgumentError) { c.contacts.topics.update("con_1", "nope") }
    assert_raises(ArgumentError) { c.emails.get("") }
    assert_raises(ArgumentError) { c.domains.list(request_options: { tiemout: 1 }) }
    assert_raises(ArgumentError) { c.domains.list(request_options: "fast") }
    assert_raises(ArgumentError) { c.broadcasts.send("bc_1", "bc_2") }
  end

  def test_path_parameters_are_percent_encoded
    stub = stub_request(:get, "#{IsentTest::BASE}/contacts/a%2Fb%20c@x.io").to_return(json(200, { id: "con_1" }))
    client.contacts.get("a/b c@x.io")

    assert_requested stub
  end

  def test_simulate_returns_a_preview_and_sample_event_without_an_idempotency_key
    preview = { subject: "Hi Alex", text: "Welcome", html: nil }
    event = { type: "email.received", created_at: "2026-01-01T00:00:00Z", data: { "email_id" => "em_test_1" } }
    stub_api(:post, "/sandbox/emails", body: { id: "em_test_1", preview: preview, event: event })
    result = client.emails.simulate(from: EMAIL[:from], to: [EMAIL[:to]], subject: "Hi {{firstName}}",
                                    text: "Welcome", variables: { "firstName" => "Alex" }, event: "email.received")

    assert_equal "Hi Alex", result.preview.subject
    assert_nil result.preview.html
    assert_equal "email.received", result.event.type
    assert_equal "em_test_1", result.event.data["email_id"]
    assert_equal({ "firstName" => "Alex" }, sent_bodies(:post, "/sandbox/emails").last["variables"])
    assert_not_requested(:post, "#{IsentTest::BASE}/sandbox/emails") { |r| r.headers.key?("Idempotency-Key") }
  end

  def test_simulate_requires_content
    assert_raises(ArgumentError) { client.emails.simulate(**EMAIL.except(:html), event: "email.delivered") }
    assert_not_requested :post, "#{IsentTest::BASE}/sandbox/emails"
  end

  def test_times_and_dates_are_sent_as_iso_8601
    stub_api(:patch, "/emails/em_1", body: { id: "em_1" })
    client.emails.update("em_1", scheduled_at: Time.new(2030, 1, 1, 11, 0, 0, "+02:00"))

    assert_equal [{ "scheduled_at" => "2030-01-01T09:00:00.000Z" }], sent_bodies(:patch, "/emails/em_1")
    stub_api(:post, "/broadcasts/bc_1/send", body: { id: "bc_1" })
    client.broadcasts.send("bc_1", scheduled_at: Date.new(2030, 1, 2))

    assert_equal [{ "scheduled_at" => "2030-01-02" }], sent_bodies(:post, "/broadcasts/bc_1/send")
  end

  def test_one_address_per_recipient_field_is_sent_as_an_array
    stub_api(:post, "/emails", body: { id: "em_1" })
    stub_api(:post, "/emails/batch", body: { data: [] })
    one = { to: "a@x.io", cc: "b@x.io", bcc: "c@x.io", reply_to: "d@x.io" }
    listed = { "to" => ["a@x.io"], "cc" => ["b@x.io"], "bcc" => ["c@x.io"], "reply_to" => ["d@x.io"] }
    client.emails.send(**one, text: "Hi")
    client.emails.send_email(**one, text: "Hi")
    client.emails.batch([one.merge(text: "Hi"), { to: ["e@x.io"], reply_to: "f@x.io", text: "Hi" }])

    assert_equal [listed.merge("text" => "Hi")] * 2, sent_bodies(:post, "/emails")
    assert_equal [[listed.merge("text" => "Hi"), { "to" => ["e@x.io"], "reply_to" => ["f@x.io"], "text" => "Hi" }]],
                 sent_bodies(:post, "/emails/batch")
  end

  def test_a_batch_refuses_attachments_and_scheduling_before_sending
    skip_outside_signatures
    [{ attachments: [{ filename: "a.txt", bytes: "hi" }] }, { "scheduled_at" => "in 1 hour" }].each do |extra|
      error = assert_raises(ArgumentError) { client.emails.batch([EMAIL, EMAIL.merge(extra)]) }

      assert_match(/unknown keyword: :(attachments|scheduled_at)/, error.message)
    end
    assert_not_requested :post, "#{IsentTest::BASE}/emails/batch"
  end

  def test_api_keys_and_templates_carry_the_fields_of_the_synced_api
    stub_api(:post, "/api-keys", status: 201,
                                 body: { id: "key_2", token: "is_live_x", expires_at: "2027-01-01T00:00:00.000Z",
                                         parent_key_id: "key_1" })
    key = client.api_keys.create(name: "CI")

    assert_equal ["2027-01-01T00:00:00.000Z", "key_1"], [key.expires_at, key.parent_key_id]

    stub_api(:post, "/templates", status: 201,
                                  body: { id: "tmpl_1", preview_text: "Thanks", editor: "html",
                                          variables: [{ key: "u", type: "url", required: true }] })
    template = client.templates.create(name: "Receipt", preview_text: "Thanks",
                                       variables: [{ key: "u", type: "url", required: true },
                                                   { key: "d", type: "date", required: false }])

    assert_equal %w[Thanks html], [template.preview_text, template.editor]
    assert_predicate template.variables.first, :required?
    assert_equal({ "name" => "Receipt", "preview_text" => "Thanks",
                   "variables" => [{ "key" => "u", "type" => "url", "required" => true },
                                   { "key" => "d", "type" => "date", "required" => false }] },
                 sent_bodies(:post, "/templates").last)

    stub_api(:patch, "/templates/tmpl_1", body: { id: "tmpl_1", preview_text: nil })
    client.templates.update("tmpl_1", preview_text: nil)

    assert_equal [{ "preview_text" => nil }], sent_bodies(:patch, "/templates/tmpl_1")
  end

  def test_nil_clears_the_tracking_subdomain_the_webhook_description_and_the_broadcast_from
    stub_api(:patch, "/domains/dom_1", body: { id: "dom_1" })
    stub_api(:patch, "/webhooks/wh_1", body: { id: "wh_1" })
    stub_api(:patch, "/broadcasts/bc_1", body: { id: "bc_1" })
    client.domains.update("dom_1", tracking_subdomain: nil)
    client.webhooks.update("wh_1", description: nil)
    client.broadcasts.update("bc_1", from: nil)

    assert_equal [{ "tracking_subdomain" => nil }], sent_bodies(:patch, "/domains/dom_1")
    assert_equal [{ "description" => nil }], sent_bodies(:patch, "/webhooks/wh_1")
    assert_equal [{ "from" => nil }], sent_bodies(:patch, "/broadcasts/bc_1")
  end

  def test_free_form_maps_keep_their_keys
    stub_api(:post, "/emails", body: { id: "em_1" })
    client.emails.send(to: "a@x.io", headers: { "X-Entity-Ref-ID" => "42" },
                       template: { id: "welcome", variables: { "first_name" => "Amira", "orderTotal" => 12 } })

    variables = { "first_name" => "Amira", "orderTotal" => 12 }

    assert_equal({ "to" => ["a@x.io"], "headers" => { "X-Entity-Ref-ID" => "42" },
                   "template" => { "id" => "welcome", "variables" => variables } },
                 sent_bodies(:post, "/emails").last)
  end

  def test_object_send_still_works_on_resources
    c = client

    assert_equal "#<Isent::Resources::Emails>", c.emails.send(:inspect)
    assert_equal "#<Isent::Resources::Events>", c.events.send(:inspect)
    assert_equal "#<Isent::Resources::Broadcasts>", c.broadcasts.send(:inspect)
    assert_kind_of Isent::Resources::Emails, c.emails.__send__(:itself)
    stub_api(:get, "/domains", body: { object: "list", has_more: false, data: [] })

    assert_instance_of Isent::Models::DomainList, c.domains.public_send(:list) # rubocop:disable Style/SendWithLiteralMethodName
  end

  def test_an_empty_answer_returns_nil
    skip_outside_signatures
    stub_request(:delete, "#{IsentTest::BASE}/domains/dom_1").to_return(status: 204, body: "")

    assert_nil client.domains.delete("dom_1")
  end
end
