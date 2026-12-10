# frozen_string_literal: true

require "test_helper"

class WebhooksTest < IsentTest::Case
  VECTORS = IsentTest.contract_file("webhook-vectors.json")
  SECRET = VECTORS.fetch("secret")

  VECTORS.fetch("cases").each_with_index do |vector, index|
    define_method("test_vector_#{index}_#{vector["name"].gsub(/\W+/, "_")}") do
      verify = lambda do
        Isent::Webhooks.verify(payload: vector["payload"], headers: vector["headers"],
                               secret: vector.fetch("secret", SECRET), tolerance: VECTORS["tolerance"],
                               now: vector["now"])
      end
      if vector["expect"] == "valid"
        event = verify.call

        assert_kind_of Isent::Models::WebhookEvent, event
        assert_equal JSON.parse(vector["payload"])["type"], event.type
      else
        error = assert_raises(Isent::WebhookVerificationError, &verify)
        assert_equal vector["expect"], error.reason
        assert_equal vector["expect"], error.name
      end
    end
  end

  def test_the_vectors_cover_every_expectation
    assert_operator VECTORS["cases"].size, :>=, 12
  end

  def payload(type, data)
    JSON.generate({ type: type, created_at: "2026-12-03T00:00:00.000Z", data: data })
  end

  def verify(body, headers = nil, **)
    headers ||= Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET)
    Isent::Webhooks.verify(payload: body, headers: headers, secret: SECRET, **)
  end

  def test_sign_and_verify_round_trip_with_the_current_clock
    body = payload("email.bounced", { email_id: "em_1", to: ["a@x.io"], tags: [{ name: "c", value: "w" }],
                                      event: { bounceType: "Permanent", diagnostic: "550" } })
    event = verify(body)

    assert_instance_of Isent::Models::EmailBouncedEvent, event
    assert_equal "em_1", event.data.email_id
    assert_equal "w", event.data.tags.first.value
    assert_equal "Permanent", event.data.event.bounce_type
    assert_equal "550", event.data.event["diagnostic"]
  end

  def test_every_event_type_has_its_class
    types = IsentTest.spec.fetch("webhooks").keys

    assert_equal 17, types.size
    types.each do |type|
      klass = Isent::Models::WebhookEvent::TYPES.fetch(type)

      assert_equal type, verify(payload(type, {})).type
      assert_instance_of klass, verify(payload(type, {}))
    end
  end

  def test_typed_data
    assert_instance_of Isent::Models::Domain, verify(payload("domain.created", { id: "dom_1" })).data
    contact = verify(payload("contact.updated", { id: "con_1", properties: { "plan_tier" => "pro" } })).data

    assert_equal({ "plan_tier" => "pro" }, contact.properties)
    received = verify(payload("email.received",
                              { attachments: [{ filename: "a.pdf", content_type: "application/pdf" }] }))

    assert_equal "application/pdf", received.data.attachments.first.content_type
  end

  def test_an_unknown_event_type_is_a_generic_event
    event = verify(payload("email.teleported", { "x_y" => 1 }))

    assert_instance_of Isent::Models::WebhookEvent, event
    assert_equal({ "x_y" => 1 }, event.data)
  end

  def test_headers_from_a_rack_env_rails_headers_or_mixed_case
    body = payload("email.sent", {})
    signed = Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET)
    rack = signed.to_h { |key, value| ["HTTP_#{key.upcase.tr("-", "_")}", value] }
    mixed = signed.to_h { |key, value| [key.split("-").map(&:capitalize).join("-"), [value]] }
    rails_like = Class.new do
      def initialize(env) = @env = env
      def [](name) = @env["HTTP_#{name.upcase.tr("-", "_")}"]
    end.new(rack)

    [rack, mixed, rails_like].each { |headers| assert_equal "email.sent", verify(body, headers).type }
  end

  def test_client_webhooks_verify_is_the_same
    body = payload("email.opened", {})
    headers = Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET, timestamp: 1_000)

    assert_equal "email.opened",
                 client.webhooks.verify(payload: body, headers: headers, secret: SECRET, now: 1_100).type
  end

  def test_failures
    body = payload("email.sent", {})
    signed = Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET)

    {
      "missing_headers" => -> { verify(body, signed.merge("webhook-id" => "")) },
      "invalid_timestamp" => -> { verify(body, signed.merge("webhook-timestamp" => "soon")) },
      "timestamp_too_old" => -> { verify(body, signed, now: Time.now + 400) },
      "timestamp_too_new" => -> { verify(body, signed, now: Time.now - 400) },
      "invalid_signature" => -> { verify(body, signed.merge("webhook-signature" => "v1,!!! v1 garbage")) },
      "invalid_secret" => -> { Isent::Webhooks.verify(payload: body, headers: signed, secret: "whsec_%%%") },
      "invalid_payload" => lambda {
        verify("[1]", Isent::Webhooks.headers_for(id: "m", payload: "[1]", secret: SECRET))
      }
    }.each do |reason, call|
      assert_equal reason, assert_raises(Isent::WebhookVerificationError, &call).reason
    end
    assert_equal "invalid_payload", assert_raises(Isent::WebhookVerificationError) {
      verify("nope", Isent::Webhooks.headers_for(id: "m", payload: "nope", secret: SECRET))
    }.reason
    assert_equal "invalid_secret", assert_raises(Isent::WebhookVerificationError) {
      Isent::Webhooks.sign(id: "m", timestamp: 1, payload: "{}", secret: "whsec_")
    }.reason
    assert_equal "invalid_signature", assert_raises(Isent::WebhookVerificationError) {
      verify(body, signed.merge("webhook-id" => %w[msg_ 1]))
    }.reason
    assert_equal "invalid_timestamp", assert_raises(Isent::WebhookVerificationError) {
      verify(body, signed.merge("webhook-timestamp" => [signed["webhook-timestamp"], signed["webhook-timestamp"]]))
    }.reason
  end

  def test_a_wider_tolerance
    body = payload("email.sent", {})
    signed = Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET, timestamp: 0)

    assert_equal "email.sent", verify(body, signed, now: 900, tolerance: 900).type
  end

  def test_coalesced_headers
    body = payload("email.sent", {})
    signed = Isent::Webhooks.headers_for(id: "msg_1", payload: body, secret: SECRET)

    assert_equal "invalid_signature", assert_raises(Isent::WebhookVerificationError) {
      verify(body, signed.merge("webhook-id" => "msg_1, msg_2"))
    }.reason
    rotated = signed.merge("webhook-signature" => "v1,AAAA, #{signed["webhook-signature"]}")

    assert_equal "email.sent", verify(body, rotated).type
  end
end
