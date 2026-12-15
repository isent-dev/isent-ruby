# frozen_string_literal: true

require "test_helper"
require "pp"

class ModelsTest < IsentTest::Case
  CONTACT = {
    "object" => "contact", "id" => "con_1", "email" => "amira@example.com", "first_name" => "Amira",
    "unsubscribed" => false, "properties" => { "plan_tier" => "pro", "signupSource" => "ads" }, "brand_new" => 1
  }.freeze

  def contact
    Isent::Models::Contact.new(CONTACT)
  end

  def test_partial_event_acceptance
    run = { "object" => "automation_run", "id" => "run_1", "automation_id" => "au_1", "status" => "running" }
    data = { "object" => "event", "event" => "order.paid", "contact_id" => "con_1", "runs" => [run] }

    assert_nil Isent::Models::EventAccepted.new(data).limit_reached

    event = Isent::Models::EventAccepted.new(data.merge("limit_reached" => true))

    assert_predicate event, :limit_reached?
    assert_equal "run_1", event.runs.first.id
  end

  def test_method_and_hash_access
    c = contact

    assert_equal "Amira", c.first_name
    assert_equal "Amira", c[:first_name]
    assert_equal "Amira", c["first_name"]
    refute_predicate c, :unsubscribed?
    assert_nil c.last_name
    assert c.key?(:email)
    refute c.key?(:last_name)
    assert_equal "pro", c.dig(:properties, "plan_tier")
    assert_equal "x", c.fetch(:last_name, "x")
    assert_raises(KeyError) { c.fetch(:last_name) }
    assert_includes c.keys, :brand_new
  end

  def test_user_data_keeps_string_keys_and_unknown_fields_are_kept
    assert_equal({ "plan_tier" => "pro", "signupSource" => "ads" }, contact.properties)
    assert_equal 1, contact[:brand_new]
    assert_equal({ object: "contact", id: "con_1", email: "amira@example.com", first_name: "Amira",
                   unsubscribed: false, properties: { "plan_tier" => "pro", "signupSource" => "ads" }, brand_new: 1 },
                 contact.to_h)
  end

  def test_nested_models
    detail = Isent::Models::EmailDetail.new(
      "id" => "em_1", "tags" => [{ "name" => "a", "value" => "b" }],
      "attachments" => [{ "filename" => "a.pdf", "contentType" => "application/pdf", "size" => 3 }],
      "events" => [{ "type" => "delivered", "occurred_at" => "t", "data" => { "smtpResponse" => "250" } }]
    )

    assert_equal "b", detail.tags.first.value
    assert_equal "application/pdf", detail.attachments.first.content_type
    assert_equal({ "smtpResponse" => "250" }, detail.events.first.data)
    assert_equal({ name: "a", value: "b" }, detail.to_h[:tags].first)
  end

  def test_sent_content_id_metadata_preserves_the_content_type_wire_name
    file = { "filename" => "logo.png", "contentType" => "image/png", "size" => 3, "content_id" => "logo" }
    stub_api(:get, "/emails/em_1", body: { id: "em_1", attachments: [file, file.except("content_id")] })
    inline, regular = client.emails.get("em_1").attachments

    assert_equal "image/png", inline.content_type
    assert_equal "logo", inline.content_id
    assert_equal file, inline.as_json
    assert_nil regular.content_id
    refute regular.key?(:content_id)
  end

  def test_pattern_matching
    result = case contact
             in { email: String => email, unsubscribed: false } then email
             end

    assert_equal "amira@example.com", result
    assert_equal({ id: "con_1" }, contact.deconstruct_keys(%i[id missing]))
    assert_equal contact.to_h, contact.deconstruct_keys(nil)
  end

  def test_json_equality_and_inspect
    assert_equal CONTACT, JSON.parse(contact.to_json)
    assert_equal contact, contact
    assert_equal contact.hash, Isent::Models::Contact.new(CONTACT).hash
    refute_equal contact, Isent::Models::Contact.new(CONTACT.merge("id" => "con_2"))
    assert_includes contact.inspect, '#<Isent::Models::Contact object="contact", id="con_1"'
    assert_equal contact.inspect, contact.to_s
    assert_instance_of Isent::Models::Domain, Isent::Models::DomainList.new("data" => [{ "id" => "a" }]).first
  end

  SECRETS = {
    Isent::Models::ApiKeyCreated => ["token", 'is_live_se"cr\\et'],
    Isent::Models::WebhookWithSecret => %w[signing_secret whsec_abc]
  }.freeze

  def test_secrets_are_filtered_from_inspect_to_s_and_pp
    SECRETS.each do |klass, (field, secret)|
      model = klass.new("id" => "x_1", field => secret)
      outputs = {
        inspect: model.inspect, to_s: model.to_s, interpolation: "created: #{model}", pp: PP.pp(model, +""),
        puts: capture_io { puts model }.first, p: capture_io { p model }.first
      }

      assert_equal secret, model.public_send(field), "#{klass} accessor"
      assert_equal secret, model[field]
      assert_equal secret, model.to_h[field.to_sym]
      assert_equal secret, model.as_json[field]
      outputs.each do |via, text|
        refute_includes text, secret, "#{klass} #{via}"
        refute_includes text, "whsec_", "#{klass} #{via}"
        refute_includes text, "is_live_", "#{klass} #{via}"
      end
      outputs.each_key do |via|
        assert_includes outputs[via], "#{field}=\"[FILTERED]\"", "#{klass} #{via}"
      end
    end
  end

  def test_a_missing_secret_shows_as_nil
    assert_includes Isent::Models::ApiKeyCreated.new("id" => "key_1", "token" => nil).to_s, "token=nil"
  end

  def test_secret_fields_are_inherited_and_declared
    assert_equal ["token"], Isent::Models::ApiKeyCreated.secret_attributes
    assert_equal ["signing_secret"], Isent::Models::WebhookWithSecret.secret_attributes
    assert_empty Isent::Models::ApiKey.secret_attributes
    assert_empty Isent::Models::Webhook.secret_attributes
    assert_equal ["token"], Class.new(Isent::Models::ApiKeyCreated).secret_attributes
  end

  def test_values_that_do_not_match_the_declared_type_are_kept
    skip_outside_signatures
    domain = Isent::Models::Domain.new("records" => "unexpected", "id" => 1)

    assert_equal "unexpected", domain.records
    assert_equal 1, domain.id
    assert_equal "plain", Isent::Models::Domain.build("plain")
  end

  def test_symbol_keys_are_accepted
    assert_equal "dom_1", Isent::Models::Domain.new(id: "dom_1").id
  end
end
