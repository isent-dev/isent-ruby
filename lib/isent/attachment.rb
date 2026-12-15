# frozen_string_literal: true

require "uri"

module Isent
  # A file to attach to an email, ready to send (base64 for the wire).
  #
  #   Isent::Attachment.from_path("invoice.pdf")
  #   Isent::Attachment.from_bytes(pdf, filename: "invoice.pdf", content_type: "application/pdf")
  #   Isent::Attachment.from_io(params[:file])   # an IO, StringIO, Tempfile or uploaded file
  #
  # `emails.send(attachments: [...])` also takes hashes, encoded when the email is sent: `{ path: }`, `{ io: }`,
  # `{ bytes: }`, `{ url: }` (downloaded then, within the call's timeout) or `{ content: }` (already base64), each
  # with optional `filename:`, `content_type:` and `content_id:`. Use a bare id like "logo" for an inline file
  # referenced as "cid:logo" in HTML. Failures raise {Isent::InvalidAttachmentError} (a download that takes too
  # long raises {Isent::TimeoutError}).
  class Attachment
    SOURCES = %i[content bytes path io url].freeze
    KEYS = (SOURCES + %i[filename content_type content_id]).freeze
    MAX_REDIRECTS = 10
    # The most a URL attachment may hold, in bytes: the API's limit for the attachments of one email (3 MB).
    MAX_DOWNLOAD_BYTES = 3 * 1024 * 1024
    KEYWORD_KINDS = %i[key keyreq].freeze
    IS_INT = ::Kernel.instance_method(:instance_of?)

    attr_reader :filename, :content, :content_type, :content_id

    # `content` is base64.
    def initialize(filename:, content:, content_type: nil, content_id: nil, shown_filename: nil)
      raise InvalidAttachmentError, "An attachment needs a filename." if Util.blank?(filename)
      raise InvalidAttachmentError, "An attachment's content must be a base64 String." unless content.is_a?(String)

      @filename = filename.to_s
      @shown_filename = (shown_filename || @filename).to_s
      @content = content
      @content_type = content_type&.to_s
      @content_id = content_id&.to_s
    end

    class << self
      # Reads a file now. The filename defaults to the file's name.
      def from_path(path, filename: nil, **)
        from_bytes(File.binread(path.to_s), filename: filename || File.basename(path.to_s), **)
      rescue SystemCallError, IOError => e
        raise InvalidAttachmentError, "Could not read the attachment #{path}: #{e.message}"
      end

      # Raw bytes (a String).
      def from_bytes(bytes, filename:, content_type: nil, content_id: nil)
        unless bytes.is_a?(String)
          raise InvalidAttachmentError, "An attachment's bytes must be a String, not #{bytes.class}."
        end

        new(filename: filename, content: encode64(bytes), content_type: content_type, content_id: content_id)
      end

      # Reads an IO-like object (`read`) from its current position. The filename and content type default to the
      # object's `original_filename` or `path`, and its `content_type`, as an uploaded file has them.
      def from_io(io, filename: nil, content_type: nil, content_id: nil)
        raise InvalidAttachmentError, "An attachment's io must respond to read." unless io.respond_to?(:read)

        bytes = io.read
        raise InvalidAttachmentError, "The attachment's io returned no data." unless bytes.is_a?(String)

        new(filename: filename || io_filename(io), content: encode64(bytes), content_id: content_id,
            content_type: content_type || (io.content_type if io.respond_to?(:content_type)))
      rescue SystemCallError, IOError => e
        raise InvalidAttachmentError, "Could not read the attachment: #{e.message}"
      end

      # Downloads a URL now, following up to 10 redirects to http or https URLs (never from https to http). The
      # filename defaults to the URL's last path segment, the content type to the response's. Takes `timeout`
      # seconds at most per request; a body over 3 MB, the API's limit, raises {Isent::InvalidAttachmentError}.
      def from_url(url, filename: nil, content_type: nil, content_id: nil, timeout: 30, transport: Transport.new)
        uri = parse_url(url)
        result = download(uri, transport, timeout)
        new(filename: filename || url_filename(uri), shown_filename: filename || "[from-url]", content_id: content_id,
            content: encode64(result.body), content_type: content_type || media_type(result.headers["content-type"]))
      end

      # The wire form of one attachment given to emails.send: an Attachment, or a Hash with one source.
      # @api private
      def encode(item, timeout:, transport:)
        attachment = case item
                     when Attachment then item
                     when Hash then from_hash(item.transform_keys(&:to_sym), timeout, transport)
                     else raise InvalidAttachmentError, "An attachment must be a Hash or an Isent::Attachment."
                     end
        attachment.to_h
      end

      private

      def from_hash(hash, timeout, transport)
        unknown = hash.keys - KEYS
        if unknown.any?
          raise InvalidAttachmentError,
                "Unknown attachment key#{"s" if unknown.size > 1}: #{unknown.join(", ")}."
        end

        sources = SOURCES.select { |key| hash.key?(key) }
        raise InvalidAttachmentError, "An attachment needs one of #{SOURCES.join(", ")}." unless sources.size == 1

        options = { filename: hash[:filename], content_type: hash[:content_type], content_id: hash[:content_id] }
        case sources.first
        when :content then new(**options, content: hash[:content])
        when :bytes then from_bytes(hash[:bytes], **options)
        when :path then from_path(hash[:path], **options)
        when :io then from_io(hash[:io], **options)
        else from_url(hash[:url], **options, timeout: timeout, transport: transport)
        end
      end

      def encode64(bytes) = [bytes].pack("m0")

      def io_filename(io)
        (io.original_filename if io.respond_to?(:original_filename)) ||
          (File.basename(io.path.to_s) if io.respond_to?(:path) && io.path)
      end

      def parse_url(url)
        uri = URI.parse(url.to_s)
        return uri if uri.is_a?(URI::HTTP) && uri.host

        raise InvalidAttachmentError, "The attachment URL <invalid-url> is not an absolute http(s) URL."
      rescue URI::Error, ArgumentError
        raise InvalidAttachmentError, "The attachment URL <invalid-url> is not an absolute http(s) URL.", cause: nil
      end

      def shown_url(uri) = "#{uri.scheme.downcase}://#{uri.host}#{":#{uri.port}" if uri.port != uri.default_port}"

      def download(uri, transport, timeout)
        start = uri
        (MAX_REDIRECTS + 1).times do
          result = fetch(start, uri, transport, timeout)
          return result if (200..299).cover?(result.status)

          location = result.headers["location"]
          unless (300..399).cover?(result.status) && location
            raise InvalidAttachmentError, "Could not fetch the attachment #{shown_url(start)}: HTTP #{result.status}."
          end

          uri = redirect(start, uri, location)
        end
        raise InvalidAttachmentError, "Could not fetch the attachment #{shown_url(start)}: too many redirects."
      end

      def redirect(start, from, location)
        target = from.merge(location)
        unless target.is_a?(URI::HTTP) && target.host && !(from.scheme == "https" && target.scheme != "https")
          raise InvalidAttachmentError, "Could not fetch the attachment #{shown_url(start)}: it redirects from " \
                                        "#{from.scheme} to #{target.scheme}."
        end

        target
      rescue URI::Error, ArgumentError
        raise InvalidAttachmentError, "Could not fetch the attachment #{shown_url(start)}: " \
                                      "it redirects to an invalid URL.", cause: nil
      end

      def fetch(start, uri, transport, timeout)
        begin
          call = { method: :get, url: uri.to_s, headers: { "user-agent" => "isent-ruby/#{VERSION}" }, body: nil,
                   timeout: timeout }
          call[:max_body_bytes] = MAX_DOWNLOAD_BYTES if capped?(transport)
          result = normalize_result(transport.call(**call))
        rescue Transport::BodyTooLarge
          raise InvalidAttachmentError, "The attachment #{shown_url(start)} is over 3 MB, the most the API accepts " \
                                        "for the attachments of one email.", cause: nil
        rescue TimeoutError
          raise TimeoutError, "Downloading the attachment #{shown_url(start)} took over #{timeout} s.", cause: nil
        rescue StandardError
          raise InvalidAttachmentError, "Could not fetch the attachment #{shown_url(start)}.", cause: nil
        end
        # A transport of your own may not stop early: its whole answer is checked.
        if result.body.bytesize > MAX_DOWNLOAD_BYTES
          raise InvalidAttachmentError, "The attachment #{shown_url(start)} is over 3 MB, the most the API accepts " \
                                        "for the attachments of one email."
        end

        result
      end

      def normalize_result(raw)
        status = raw.status
        raise ArgumentError, "invalid status" unless IS_INT.bind_call(status, ::Integer) && status.between?(100, 999)

        headers = (raw.headers || {}).to_h.each_with_object({}) do |(key, value), acc|
          acc[scrub_utf8(key).downcase] = value.nil? ? nil : scrub_utf8(value)
        end
        body = raw.body.nil? ? "".b : ::String.new(String(raw.body), encoding: Encoding::BINARY)
        Transport::Result.new(status: status, headers: headers, body: body)
      end

      def scrub_utf8(val) = ::String.new(String(val)).b.force_encoding(Encoding::UTF_8).scrub

      # Whether the transport's `call` names `max_body_bytes:` (as {Isent::Transport}'s does), to stop reading early.
      # A `call(**options)` may hand its options to a stricter transport, so it is not given the keyword.
      def capped?(transport)
        transport.method(:call).parameters.any? { |kind, name| KEYWORD_KINDS.include?(kind) && name == :max_body_bytes }
      end

      def media_type(header) = header.to_s.split(";").first.to_s.strip.then { _1 unless _1.empty? }

      # The last path segment, percent-decoded. A malformed `%` sequence stays as written and bytes that are not
      # UTF-8 become U+FFFD, so an odd URL still gives a filename instead of an error.
      def url_filename(uri)
        segment = uri.path.to_s.split("/").reject(&:empty?).last.to_s
        segment.b.gsub(/%\h\h/) { |escape| escape[1, 2].hex.chr }.force_encoding(Encoding::UTF_8).scrub
      end
    end

    # The attachment as the API takes it.
    def to_h = { filename: filename, content: content, content_type: content_type, content_id: content_id }.compact

    def inspect
      "#<#{self.class.name} filename=#{@shown_filename.inspect} content_type=#{content_type.inspect} " \
        "bytes=#{(content.bytesize * 3 / 4) - content.count("=")}>"
    end
  end
end
