# frozen_string_literal: true

require "test_helper"

class ReceivedEmailsTest < IsentTest::Case
  BASE = "#{IsentTest::BASE}/received-emails".freeze
  EMAIL = {
    object: "email", id: "em_1", direction: "inbound", domain_id: "dom_1", from: "sender@example.com",
    to: ["sales@example.com"], subject: "Invoice", envelope_recipient: "sales+team@example.com",
    received_at: "2026-01-02T00:00:00Z"
  }.freeze

  def test_pagination_keeps_recipient_query_and_domain
    filters = { recipient: EMAIL[:envelope_recipient], query: "invoice & receipt", domain_id: "dom_1", limit: 1 }
    first = stub_request(:get, BASE).with(query: filters.merge(after: "em_0"))
                                    .to_return(json(200, { object: "list", has_more: true, data: [EMAIL] }))
    second = stub_request(:get, BASE).with(query: filters.merge(after: "em_1"))
                                     .to_return(json(200, { object: "list", has_more: false, data: [] }))
    emails = client.received_emails.iterate(**filters, after: "em_0")

    assert_not_requested first
    item = emails.to_a.fetch(0)

    assert_instance_of Isent::Models::ReceivedEmail, item
    assert_equal EMAIL[:envelope_recipient], item.envelope_recipient
    assert_equal "inbound", item.direction
    assert_requested second
  end

  def test_get_preserves_header_keys_and_models_attachment_metadata
    file = { id: "att_1", filename: "receipt.pdf", content_type: "application/pdf", size: 42,
             content_id: nil, disposition: "attachment", available: true }
    data = EMAIL.merge(cc: [], reply_to: [], text: "Private body", html: nil, headers: { "X-Custom" => "Header" },
                       message_id: "<id@example.com>", in_reply_to: nil, error: nil,
                       attachments: [file, file.merge(id: nil, available: false)])
    stub_request(:get, "#{BASE}/em_1").to_return(json(200, data))
    email = client.received_emails.get("em_1")

    assert_equal "Private body", email.text
    assert_nil email.html
    assert_equal "Header", email.headers["X-Custom"]
    refute_includes email.inspect, "Private body"
    assert_instance_of Isent::Models::ReceivedEmailAttachment, email.attachments.first
    assert_predicate email.attachments.first, :available?
    assert_equal "application/pdf", email.attachments.first.content_type
    refute_predicate email.attachments.last, :available?
    assert_nil email.attachments.last.id
  end

  def test_download_encodes_both_ids_and_keeps_arbitrary_bytes_and_headers
    bytes = "\x00\xFF\x80\r\nraw\x00".b
    response = { "content-type" => "application/octet-stream", "content-disposition" => "attachment" }
    transport = IsentTest::RecordingTransport.new do |**|
      Isent::Transport::Result.new(status: 200, headers: response, body: bytes)
    end
    downloads = client(transport: transport).received_emails.attachments
    file = downloads.download("em/a ?", "att/#%", request_options: { timeout: 5 })

    assert_equal "/v1/received-emails/em%2Fa%20%3F/attachments/att%2F%23%25", transport.last.path
    assert_equal "application/octet-stream", transport.last.headers["accept"]
    assert_equal 5, transport.last.timeout
    assert_equal bytes, file
    assert_equal Encoding::BINARY, file.encoding
    assert_equal "attachment", file.last_response.headers["content-disposition"]
    refute_includes file.inspect, "raw"
  end

  def test_download_handles_empty_and_json_files_as_bytes
    stub_request(:get, "#{BASE}/em_1/attachments/att_1").to_return({ body: "" }, json(200, { ok: true }))
    downloads = client.received_emails.attachments

    assert_empty downloads.download("em_1", "att_1")
    assert_equal '{"ok":true}', downloads.download("em_1", "att_1")
  end

  def test_download_retries_transient_errors_then_raises_a_json_api_error
    stub_request(:get, "#{BASE}/em_1/attachments/att_1").to_return(
      json(503, {}, { "retry-after" => "0" }),
      json(404, { name: "not_found", message: "Attachment unavailable" }, { "x-request-id" => "req_1" })
    )
    error = assert_raises(Isent::NotFoundError) { client.received_emails.attachments.download("em_1", "att_1") }

    assert_equal "not_found", error.name
    assert_equal "Attachment unavailable", error.message
    assert_equal "req_1", error.request_id
  end
end
