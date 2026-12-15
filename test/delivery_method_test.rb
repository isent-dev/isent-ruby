# frozen_string_literal: true

require "test_helper"
require "open3"
require "pp"
require "rbconfig"
require "action_mailer"

class DeliveryMethodTest < IsentTest::Case
  class Mailer < ActionMailer::Base
    default from: "Acme <hello@mail.acme.com>"

    def welcome
      headers["X-Entity-Ref-ID"] = "42"
      headers["X-Isent-Tags"] = "category=welcome, plan = pro"
      headers["X-Isent-Scheduled-At"] = "in 1 hour"
      headers["X-Isent-Idempotency-Key"] = "welcome-42"
      attachments["hello.txt"] = { mime_type: "text/plain", content: "hello" }
      mail(to: "Amira Z. <amira@example.com>", cc: "zoe@example.com", bcc: "audit@acme.com",
           reply_to: "support@acme.com", subject: "Welcome to Acme") do |format|
        format.text { render plain: "Hi Amira" }
        format.html { render html: "<p>Hi Amira</p>".html_safe }
      end
    end

    def plain
      mail(to: "amira@example.com", subject: "Plain", body: "Just text", content_type: "text/plain")
    end

    def html_only
      mail(to: "amira@example.com", subject: "HTML", body: "<b>Bold</b>", content_type: "text/html")
    end
  end

  def setup
    super
    ActionMailer::Base.add_delivery_method :isent, Isent::DeliveryMethod
    Mailer.delivery_method = :isent
    Mailer.isent_settings = { api_key: IsentTest::KEY, base_url: IsentTest::BASE }
    Mailer.raise_delivery_errors = true
  end

  def test_action_mailer_sends_through_the_api
    stub = stub_request(:post, "#{IsentTest::BASE}/emails").with(headers: { "Idempotency-Key" => "welcome-42" })
                                                           .to_return(json(200, { id: "em_1" }))
    message = Mailer.welcome.deliver_now
    sent = sent_bodies(:post, "/emails").last

    assert_requested stub

    assert_equal "Acme <hello@mail.acme.com>", sent["from"]
    assert_equal ["\"Amira Z.\" <amira@example.com>"], sent["to"]
    assert_equal ["zoe@example.com"], sent["cc"]
    assert_equal ["audit@acme.com"], sent["bcc"]
    assert_equal ["support@acme.com"], sent["reply_to"]
    assert_equal "Welcome to Acme", sent["subject"]
    assert_equal "<p>Hi Amira</p>", sent["html"]
    assert_equal "Hi Amira", sent["text"]
    assert_equal "in 1 hour", sent["scheduled_at"]
    assert_equal [{ "name" => "category", "value" => "welcome" }, { "name" => "plan", "value" => "pro" }], sent["tags"]
    assert_equal [{ "filename" => "hello.txt", "content" => "aGVsbG8=", "content_type" => "text/plain" }],
                 sent["attachments"]
    assert_equal({ "X-Entity-Ref-ID" => "42" }, sent["headers"])
    assert_equal "em_1", message.header["X-Isent-Email-Id"].value
  end

  def test_inline_content_ids_match_html_and_regular_files_stay_regular
    message = Mail.new(from: "from@example.com", to: "to@example.com", subject: "Inline")
    message.attachments["invoice.pdf"] = "invoice"
    message.attachments.inline["logo.png"] = { content: "logo", content_id: "<logo@example.com>" }
    message.attachments.inline["photo.png"] = "photo"
    photo_url = message.attachments["photo.png"].url
    html = %(<img src="cid:logo@example.com"><img src="#{photo_url}">)
    message.html_part = Mail::Part.new(content_type: "text/html", body: html)
    stub_api(:post, "/emails", body: { id: "em_1" })
    Isent::DeliveryMethod.new(client: client).deliver!(message)
    sent = sent_bodies(:post, "/emails").last
    files = sent["attachments"].to_h { |item| [item["filename"], item] }

    assert_equal html, sent["html"]
    assert_equal "logo@example.com", files["logo.png"]["content_id"]
    assert_equal photo_url, "cid:#{files["photo.png"]["content_id"]}"
    refute files["invoice.pdf"].key?("content_id")
    refute_predicate message.attachments["invoice.pdf"], :has_content_id?
  end

  def test_single_part_messages
    stub_api(:post, "/emails", body: { id: "em_2" })
    Mailer.plain.deliver_now
    Mailer.html_only.deliver_now
    bodies = sent_bodies(:post, "/emails")

    assert_equal "Just text", bodies[0]["text"]
    refute bodies[0].key?("html")
    assert_equal "<b>Bold</b>", bodies[1]["html"]
    refute bodies[1].key?("text")
    refute bodies[0].key?("headers")
  end

  def test_reserved_headers_are_stripped
    message = Mail.new do
      from "hello@mail.acme.com"
      to "amira@example.com"
      subject "Hi"
      body "Hi"
      header["Message-ID"] = "<msg-1@mail.acme.com>"
      header["DKIM-Signature"] = "v=1; a=rsa-sha256"
      header["Resent-From"] = "other@mail.acme.com"
      header["X-SES-Configuration-Set"] = "default"
      header["X-Entity-Ref-ID"] = "42"
    end
    params = Isent::DeliveryMethod.params(message)

    assert_equal({ "X-Entity-Ref-ID" => "42" }, params[:headers])

    only_reserved = Mail.new do
      from "hello@mail.acme.com"
      to "amira@example.com"
      body "Hi"
      header["DKIM-Signature"] = "v=1"
      header["X-SES-Message-Tags"] = "k=v"
    end

    refute Isent::DeliveryMethod.params(only_reserved).key?(:headers)
  end

  def test_api_errors_are_raised
    stub_api(:post, "/emails", status: 422, body: { name: "invalid_from_address", message: "Verify the domain." })
    error = assert_raises(Isent::UnprocessableEntityError) { Mailer.plain.deliver_now }

    assert_equal "invalid_from_address", error.name
  end

  def test_the_mail_gem_directly_with_return_response_and_a_client
    stub_api(:post, "/emails", body: { id: "em_3" })
    message = Mail.new do
      from "hello@mail.acme.com"
      to "amira@example.com"
      subject "Hi"
      body "Hello"
    end
    message.delivery_method(Isent::DeliveryMethod, client: client, return_response: true)

    assert_equal "em_3", message.deliver!.id
  end

  def test_the_api_key_falls_back_to_the_environment
    ENV["ISENT_API_KEY"] = "is_test_env"
    ENV["ISENT_BASE_URL"] = IsentTest::BASE
    stub = stub_request(:post, "#{IsentTest::BASE}/emails")
           .with(headers: { "Authorization" => "Bearer is_test_env" }).to_return(json(200, { id: "em_4" }))
    Isent::DeliveryMethod.new.deliver!(Mail.new(to: "a@x.io", body: "x"))

    assert_requested stub
  end

  def test_inspect_never_shows_the_api_key
    method = Isent::DeliveryMethod.new(api_key: "is_live_dm_secret", headers: { "X-Auth" => "hdr_secret" }, timeout: 5)

    assert_equal "#<Isent::DeliveryMethod timeout=5>", method.inspect
    assert_equal "#<Isent::DeliveryMethod>", Isent::DeliveryMethod.new.inspect
    [method.inspect, method.to_s, PP.pp(method, +"")].each do |text|
      refute_includes text, "is_live_dm_secret"
      refute_includes text, "hdr_secret"
    end
  end

  def test_the_railtie_registers_the_delivery_method
    script = <<~RUBY
      require "rails"
      require "action_mailer/railtie"
      require "isent"
      class App < Rails::Application
        config.eager_load = false
        config.logger = Logger.new(nil)
        config.secret_key_base = "x" * 64
        config.action_mailer.delivery_method = :isent
        config.action_mailer.isent_settings = { api_key: "is_test_railtie" }
      end
      Rails.application.initialize!
      print [ActionMailer::Base.delivery_methods[:isent], ActionMailer::Base.delivery_method,
             ActionMailer::Base.isent_settings[:api_key]].join(",")
    RUBY
    lib = File.expand_path("../lib", __dir__)
    out, err, status = Open3.capture3({ "COVERAGE" => "false" }, RbConfig.ruby, "-I", lib, "-e", script)

    assert_predicate status, :success?, err
    assert_equal "Isent::DeliveryMethod,isent,is_test_railtie", out
  end
end
