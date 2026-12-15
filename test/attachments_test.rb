# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tempfile"
require "pathname"

class AttachmentsTest < IsentTest::Case
  EMAIL = { to: "amira@example.com", subject: "Invoice", text: "Attached." }.freeze

  def sent_attachments(attachments, **)
    stub_api(:post, "/emails", body: { id: "em_1" })
    client(**).emails.send(**EMAIL, attachments: attachments)
    sent_bodies(:post, "/emails").last["attachments"]
  end

  def test_from_bytes_path_and_io
    Tempfile.create(["report", ".csv"]) do |file|
      file.write("a,b\n")
      file.flush
      io = StringIO.new("hello")
      upload = Struct.new(:original_filename, :content_type, :data) do
        def read = data
      end.new("photo.png", "image/png", "\x89PNG".b)

      assert_equal [
        { "filename" => "hi.txt", "content" => "aGVsbG8=", "content_type" => "text/plain" },
        { "filename" => File.basename(file.path), "content" => "YSxiCg==" },
        { "filename" => "io.txt", "content" => "aGVsbG8=" },
        { "filename" => "photo.png", "content" => "iVBORw==", "content_type" => "image/png" },
        { "filename" => "renamed.csv", "content" => "YSxiCg==", "content_type" => "text/csv" }
      ], sent_attachments([
                            Isent::Attachment.from_bytes("hello", filename: "hi.txt", content_type: "text/plain"),
                            { path: file.path },
                            { io: io, filename: "io.txt" },
                            Isent::Attachment.from_io(upload),
                            { path: Pathname(file.path), filename: "renamed.csv", content_type: "text/csv" }
                          ])
    end
  end

  def test_optional_content_id_survives_every_source_and_is_omitted_for_regular_files
    stub_request(:get, "https://files.example/logo.png").to_return(status: 200, body: "png")
    Tempfile.create(["logo", ".png"]) do |file|
      file.write("png")
      file.flush
      logo = Isent::Attachment.from_bytes("png", filename: "logo.png", content_type: "image/png",
                                                 content_id: "logo@example.com")
      files = sent_attachments([
                                 logo, { path: file.path, content_id: "path" },
                                 { io: StringIO.new("png"), filename: "io.png", content_id: "io" },
                                 { url: "https://files.example/logo.png", content_id: "url" },
                                 { filename: "encoded.png", content: "cG5n", content_id: "encoded" },
                                 { filename: "regular.png", bytes: "png", content_id: nil }
                               ])

      assert_equal "logo@example.com", logo.content_id
      assert_equal "image/png", files.first["content_type"]
      assert_equal(%w[logo@example.com path io url encoded], files.filter_map { |item| item["content_id"] })
      refute files.last.key?("content_id")
    end
  end

  def test_base64_content_and_bytes_in_hashes
    assert_equal [
      { "filename" => "a.txt", "content" => "aGVsbG8=", "content_type" => "text/plain" },
      { "filename" => "b.bin", "content" => "AAE=" }
    ], sent_attachments([{ "filename" => "a.txt", "content" => "aGVsbG8=", "content_type" => "text/plain" },
                         { filename: "b.bin", bytes: "\x00\x01".b }])
  end

  def test_an_io_with_a_path_names_the_attachment
    Tempfile.create(["notes", ".md"]) do |file|
      file.write("# Notes")
      file.rewind

      assert_equal File.basename(file.path), Isent::Attachment.from_io(file).filename
    end
  end

  def test_url_attachments_are_downloaded_with_redirects_and_the_calls_timeout
    stub_request(:get, "https://files.example/r%C3%A9sum%C3%A9.pdf")
      .to_return(status: 302, headers: { "Location" => "/storage/abc?sig=1" })
    stub_request(:get, "https://files.example/storage/abc?sig=1")
      .to_return(status: 200, body: "%PDF", headers: { "Content-Type" => "application/pdf; charset=binary" })

    assert_equal [{ "filename" => "résumé.pdf", "content" => "JVBERg==", "content_type" => "application/pdf" }],
                 sent_attachments([{ url: "https://files.example/r%C3%A9sum%C3%A9.pdf" }])
    transport = IsentTest::RecordingTransport.new(Isent::Transport.new)
    stub_api(:post, "/emails", body: { id: "em_1" })
    client(transport: transport, timeout: 7)
      .emails.send(**EMAIL, attachments: [{ url: "https://files.example/r%C3%A9sum%C3%A9.pdf" }],
                            request_options: { timeout: 3 })

    assert_equal [3, 3, 3], transport.exchanges.map(&:timeout)
    refute transport.exchanges.first.headers.key?("authorization")
  end

  def test_url_download_failures
    stub_request(:get, "https://files.example/missing.pdf").to_return(status: 404)
    error = assert_raises(Isent::InvalidAttachmentError) { client.emails.send(**EMAIL, attachments: [{ url: "https://files.example/missing.pdf" }]) }
    assert_match(/HTTP 404/, error.message)
    assert_equal "invalid_attachment", error.name
    stub_request(:get, "https://files.example/slow.pdf").to_timeout
    assert_raises(Isent::TimeoutError) { client.emails.send(**EMAIL, attachments: [{ url: "https://files.example/slow.pdf" }]) }
    stub_request(:get, "https://files.example/down.pdf").to_raise(Errno::ECONNRESET)
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("https://files.example/down.pdf") }
    stub_request(:get, "https://files.example/loop").to_return(status: 301, headers: { "Location" => "/loop" })

    assert_match(/too many redirects/, assert_raises(Isent::InvalidAttachmentError) do
      Isent::Attachment.from_url("https://files.example/loop")
    end.message)
    assert_requested(:get, "https://files.example/loop", times: Isent::Attachment::MAX_REDIRECTS + 1)
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("ftp://files.example/a.pdf") }
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("not a url") }
    stub_request(:get, "https://files.example/").to_return(status: 200, body: "x")
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("https://files.example/") }
  end

  def test_up_to_ten_redirects_are_followed
    10.times { |i| stub_request(:get, "https://files.example/#{i}").to_return(status: 302, headers: { "Location" => "/#{i + 1}" }) }
    stub_request(:get, "https://files.example/10").to_return(status: 200, body: "%PDF")

    assert_equal 10, Isent::Attachment::MAX_REDIRECTS
    assert_equal "JVBERg==", Isent::Attachment.from_url("https://files.example/0").content
  end

  def test_redirects_never_leave_https
    stub_request(:get, "http://files.example/a.pdf")
      .to_return(status: 301, headers: { "Location" => "https://cdn.example/a.pdf" })
    stub_request(:get, "https://cdn.example/a.pdf").to_return(status: 200, body: "%PDF")

    assert_equal "JVBERg==", Isent::Attachment.from_url("http://files.example/a.pdf").content
    ["http://cdn.example/a.pdf", "file:///etc/passwd", "ftp://cdn.example/a.pdf"].each do |location|
      stub_request(:get, "https://files.example/moved.pdf").to_return(status: 302, headers: { "Location" => location })
      error = assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("https://files.example/moved.pdf") }

      assert_match(/redirects from https to/, error.message)
    end
    assert_not_requested(:get, "http://cdn.example/a.pdf")
  end

  def test_a_download_over_the_api_limit_stops
    limit = Isent::Attachment::MAX_DOWNLOAD_BYTES
    stub_request(:get, "https://files.example/big.bin").to_return(status: 200, body: "x" * (limit + 1))
    stub_request(:get, "https://files.example/exact.bin").to_return(status: 200, body: "x" * limit)
    strict = ->(method:, url:, headers:, body:, timeout:) { Isent::Transport.new.call(method:, url:, headers:, body:, timeout:) }
    # A transport of your own that hands every option to a stricter one, as a wrapper does.
    wrapper = Class.new do
      def initialize(inner) = @inner = inner
      def call(**request) = @inner.call(**request)
    end
    transports = [Isent::Transport.new, IsentTest::RecordingTransport.new(Isent::Transport.new),
                  IsentTest::RecordingTransport.new(strict), wrapper.new(strict), wrapper.new(Isent::Transport.new)]

    transports.each do |transport|
      error = assert_raises(Isent::InvalidAttachmentError) do
        Isent::Attachment.from_url("https://files.example/big.bin", transport: transport)
      end

      assert_match(/over 3 MB/, error.message)
      assert_equal limit, Isent::Attachment.from_url("https://files.example/exact.bin", transport: transport)
                                           .content.unpack1("m0").bytesize
    end
  end

  def test_a_declared_length_over_the_limit_is_not_read
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["content-length"] = (Isent::Attachment::MAX_DOWNLOAD_BYTES + 1).to_s
    def response.read_body = raise("read")

    assert_raises(Isent::Transport::BodyTooLarge) do
      Isent::Transport.new.send(:read_capped, response, Isent::Attachment::MAX_DOWNLOAD_BYTES)
    end
  end

  def test_invalid_attachments_raise_before_any_request
    skip_outside_signatures
    [
      [{ path: "/nonexistent/file.pdf" }, /Could not read/],
      [{ filename: "a.txt" }, /needs one of/],
      [{ content: "aGk=", bytes: "hi", filename: "a.txt" }, /needs one of/],
      [{ content: "aGk=" }, /filename/],
      [{ content: 42, filename: "a.txt" }, /base64 String/],
      [{ bytes: 42, filename: "a.txt" }, /must be a String/],
      [{ io: Object.new, filename: "a.txt" }, /respond to read/],
      [{ io: StringIO.new.tap(&:close), filename: "a.txt" }, /Could not read/],
      [{ content: "aGk=", filename: "a.txt", size: 2 }, /Unknown attachment key/],
      ["a.txt", /must be a Hash/]
    ].each do |attachment, message|
      error = assert_raises(Isent::InvalidAttachmentError) { client.emails.send(**EMAIL, attachments: [attachment]) }
      assert_match message, error.message
    end
    assert_raises(Isent::InvalidAttachmentError) { client.emails.send(**EMAIL, attachments: "a.txt") }
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_io(Struct.new(:read).new(nil), filename: "a") }
    assert_not_requested :post, "#{IsentTest::BASE}/emails"
  end

  def test_a_batch_takes_no_attachments_and_reads_none
    skip_outside_signatures
    io = StringIO.new("hi")
    assert_raises(ArgumentError) { client.emails.batch([EMAIL.merge(attachments: [{ io: io, filename: "a.txt" }])]) }

    assert_equal 0, io.pos
    assert_not_requested :post, "#{IsentTest::BASE}/emails/batch"
  end

  # A URL's filename is its last segment, percent-decoded. Bytes that are not UTF-8 become U+FFFD: the filename still
  # goes to JSON, which needs UTF-8. A malformed escape is refused with the URL itself.
  def test_url_filenames_that_are_not_utf8_or_not_escapes_are_handled
    stub_request(:get, "https://files.example/caf%E9.pdf").to_return(status: 200, body: "%PDF")

    assert_equal "caf\uFFFD.pdf", Isent::Attachment.from_url("https://files.example/caf%E9.pdf").filename
    assert_equal [{ "filename" => "caf\uFFFD.pdf", "content" => "JVBERg==" }],
                 sent_attachments([{ url: "https://files.example/caf%E9.pdf" }])
    assert_equal "a%zz b+c.pdf",
                 Isent::Attachment.__send__(:url_filename, Struct.new(:path).new("/x/a%zz%20b+c.pdf"))
    assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url("https://files.example/100%.pdf") }
  end

  def test_inspect_shows_the_size_not_the_content
    attachment = Isent::Attachment.from_bytes("hello", filename: "hi.txt")

    assert_equal '#<Isent::Attachment filename="hi.txt" content_type=nil bytes=5>', attachment.inspect
  end

  def test_download_errors_strip_signed_query_userinfo_path_and_fragment
    signed = "https://user:pass@files.example/dl/tok_path_secret/a.pdf?X-Amz-Signature=secret_sig#frag"
    stub_request(:get,
                 "https://files.example/dl/tok_path_secret/a.pdf?X-Amz-Signature=secret_sig").to_return(status: 403)
    error = assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url(signed) }

    assert_includes error.message, "https://files.example"
    refute_includes error.message, "tok_path_secret"
    refute_includes error.message, "/a.pdf"
    refute_includes error.message, "secret_sig"
    refute_includes error.message, "user:pass"
    refute_includes error.message, "#frag"

    [
      "ftp://user:pass@files.example/a.pdf?sig=secret_sig",
      "http://user:pass@[::1?sig=secret_sig",
      "mailto:bad component?X-Amz-Signature=secret_sig",
      (+"https://user:pass@files.example/\xFF?X-Amz-Signature=secret_sig").force_encoding(Encoding::UTF_8)
    ].each do |bad|
      bad_err = assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url(bad) }
      assert_includes bad_err.message, "<invalid-url>"
      refute_includes bad_err.message, "files.example"
      refute_includes bad_err.message, "user:pass"
      refute_includes bad_err.message, "secret_sig"
      assert_nil bad_err.cause
    end

    mailto_redirect = ->(**_req) { Isent::Transport::Result.new(status: 302, headers: { "location" => "mailto:bad component?sig=secret_sig" }, body: "") }
    redir_err = assert_raises(Isent::InvalidAttachmentError) do
      Isent::Attachment.from_url(signed, transport: mailto_redirect)
    end
    assert_nil redir_err.cause
    refute_includes redir_err.message, "secret_sig"
  end

  def test_download_error_causes_never_expose_signed_urls
    signed = "https://user:pass@files.example/dl/tok_path_secret/a.pdf?X-Amz-Signature=secret_sig#frag"
    stub_request(:get, "https://files.example/dl/tok_path_secret/a.pdf?X-Amz-Signature=secret_sig")
      .to_raise(Errno::ECONNRESET.new("reset #{signed}"))
    error = assert_raises(Isent::InvalidAttachmentError) { Isent::Attachment.from_url(signed) }

    assert_nil error.cause
    assert_equal "Could not fetch the attachment https://files.example.", error.message

    custom_transport = ->(**_req) { raise Isent::InvalidAttachmentError, "transport leaked #{signed}" }
    injected = assert_raises(Isent::InvalidAttachmentError) do
      Isent::Attachment.from_url(signed, transport: custom_transport)
    end
    assert_nil injected.cause
    refute_includes injected.message, "secret_sig"
    refute_includes injected.message, "user:pass"

    poison_header = Object.new
    poison_header.define_singleton_method(:to_str) { raise Isent::InvalidAttachmentError, "header leaked #{signed}" }
    poison_transport = lambda do |**_req|
      Isent::Transport::Result.new(status: 200, headers: { "content-type" => poison_header }, body: "ok")
    end
    header_err = assert_raises(Isent::InvalidAttachmentError) do
      Isent::Attachment.from_url(signed, transport: poison_transport)
    end
    assert_nil header_err.cause
    refute_includes header_err.message, "secret_sig"
    refute_includes header_err.message, "user:pass"

    tainted_str_class = Class.new(String) do
      define_method(:split) { |*_a| raise Isent::InvalidAttachmentError, "subclass split leaked #{signed}" }
      define_method(:bytesize) { raise Isent::InvalidAttachmentError, "subclass bytesize leaked #{signed}" }
    end
    subclass_transport = lambda do |**_req|
      Isent::Transport::Result.new(
        status: 200,
        headers: { "content-type" => tainted_str_class.new("application/pdf; charset=utf-8") },
        body: tainted_str_class.new("%PDF")
      )
    end
    att = Isent::Attachment.from_url(signed, transport: subclass_transport)

    assert_equal "application/pdf", att.content_type
    assert_equal "JVBERg==", att.content

    ["500 ?sig=secret_sig", 99, 1000, nil].each do |bad_status|
      bad_transport = ->(**_req) { Isent::Transport::Result.new(status: bad_status, headers: {}, body: "x") }
      status_err = assert_raises(Isent::InvalidAttachmentError) do
        Isent::Attachment.from_url(signed, transport: bad_transport)
      end
      assert_equal "Could not fetch the attachment https://files.example.", status_err.message
    end
  end

  def test_rejects_spoofed_non_integer_status_objects
    signed = "https://user:pass@files.example/a.pdf?sig=secret_sig#frag"
    spoofed_status = Object.new
    spoofed_status.define_singleton_method(:is_a?) { |klass| klass == Integer }
    spoofed_status.define_singleton_method(:between?) { |_a, _b| true }
    spoofed_status.define_singleton_method(:to_s) { "500 leaked #{signed}" }
    spoof_transport = ->(**_req) { Isent::Transport::Result.new(status: spoofed_status, headers: {}, body: "x") }
    spoof_err = assert_raises(Isent::InvalidAttachmentError) do
      Isent::Attachment.from_url(signed, transport: spoof_transport)
    end
    assert_equal "Could not fetch the attachment https://files.example.", spoof_err.message
  end

  def test_url_attachment_inspect_redacts_final_segment_token_and_content
    require "pp"
    final_tok_url = "https://user:pass@files.example/dl/tok_final_segment?X-Amz-Signature=secret_sig#frag"
    ok_transport = lambda do |**_req|
      Isent::Transport::Result.new(status: 200, headers: { "content-type" => "application/pdf" }, body: "secret_pdf")
    end
    att = Isent::Attachment.from_url(final_tok_url, transport: ok_transport)

    assert_equal "tok_final_segment", att.filename
    [att.inspect, PP.pp(att, +"")].each do |dbg|
      assert_includes dbg, '"[from-url]"'
      refute_includes dbg, "tok_final_segment"
      refute_includes dbg, "secret_sig"
      refute_includes dbg, "user:pass"
      refute_includes dbg, "#frag"
      refute_includes dbg, "secret_pdf"
      refute_includes dbg, att.content
    end

    named = Isent::Attachment.from_url(final_tok_url, filename: "invoice.pdf", transport: ok_transport)

    assert_includes named.inspect, '"invoice.pdf"'
    refute_includes named.inspect, "tok_final_segment"
    refute_includes named.inspect, "secret_sig"
  end

  def test_smoke_mailbox_conformance_vectors
    prev = ENV.fetch("ISENT_SMOKE_LOAD_ONLY", nil)
    ENV["ISENT_SMOKE_LOAD_ONLY"] = "1"
    holder = Module.new
    holder.module_eval(File.read(File.expand_path("../examples/smoke.rb", __dir__)), "examples/smoke.rb")
    holder.extend(holder)
    vectors = JSON.parse(File.read(File.expand_path("../tests/contract/smoke-mailbox-vectors.json", __dir__)))

    vectors.each do |entry|
      assert_equal entry.fetch("expected"), holder.send(:extract_mailbox, entry.fetch("input")), entry.fetch("input")
    end
    list_vectors = JSON.parse(
      File.read(File.expand_path("../tests/contract/smoke-recipient-list-vectors.json", __dir__))
    )

    list_vectors.each do |entry|
      assert_equal entry.fetch("expected"),
                   holder.send(:expected_recipient?, entry.fetch("recipients"), entry.fetch("to")),
                   entry.inspect
    end
    refute holder.send(:expected_recipient?, ["smoke@example.com", 123], "smoke@example.com")
    refute holder.send(:expected_recipient?, [123, "smoke@example.com"], "smoke@example.com")
    refute holder.send(:expected_recipient?, [nil, "smoke@example.com"], "smoke@example.com")
    refute holder.send(:expected_recipient?, ["smoke@example.com", nil], "smoke@example.com")
    refute holder.send(:expected_recipient?, "smoke@example.com", "smoke@example.com")
  ensure
    ENV["ISENT_SMOKE_LOAD_ONLY"] = prev
  end
end
