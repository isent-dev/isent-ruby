# frozen_string_literal: true

module Isent
  module Resources
    # `client.emails`: send, list, read, reschedule and cancel emails.
    class Emails < Resource
      # The fields of an email (SendEmailRequest).
      SEND_PARAMS = %i[from to cc bcc reply_to subject html text tags headers attachments scheduled_at template].freeze
      SIMULATE_PARAMS = %i[from to subject event html text variables].freeze
      # The fields of an email in a batch: the API takes no attachments and no scheduling there.
      BATCH_PARAMS = (SEND_PARAMS - %i[attachments scheduled_at]).freeze
      # Sent as JSON arrays, also for one address.
      RECIPIENTS = %i[to cc bcc reply_to].freeze
      LIST_PARAMS = %i[limit after].freeze
      UPDATE_PARAMS = %i[scheduled_at].freeze

      # Sends one email now, or at `scheduled_at` (ISO 8601, a Time, or text such as "in 1 hour"). `POST /emails`
      #
      #   client.emails.send(from: "Acme <hello@mail.acme.com>", to: "amira@example.com",
      #                      subject: "Welcome", html: "<p>Hi</p>")
      #
      # Idempotent: an Idempotency-Key (UUID v7) is sent and reused on retries; pass
      # `request_options: { idempotency_key: "..." }` to use your own. `headers` (custom email headers) and
      # `template: { variables: }` are sent with their keys as given. `attachments` take {Isent::Attachment}s or
      # hashes (see there); paths, IOs and URLs are read when the email is sent, within the call's timeout.
      #
      # This `send` is the API operation, as in every isent SDK. Object#send still works: `__send__` and
      # `public_send` are untouched, and a call with a method name (`emails.send(:list)`) is forwarded to `__send__`.
      # {#send_email} is the same operation under a name that does not shadow Object#send.
      def send(*args, **fields, &)
        return __send__(*args, **fields, &) unless args.empty?

        send_email(**fields)
      end

      # The same as {#send}.
      def send_email(request_options: nil, **fields)
        permit(fields, SEND_PARAMS, required: %i[to])
        body = encode_attachments(listed_recipients(fields), Requester.options(request_options))
        request(:post, "/emails", Models::SendEmailResponse, body: body, idempotent: true,
                                                             request_options: request_options)
      end

      # Preview content and a sample event without delivering mail. `POST /sandbox/emails`
      def simulate(request_options: nil, **fields)
        permit(fields, SIMULATE_PARAMS, required: %i[from to subject event])
        raise ArgumentError, "provide html or text" unless fields[:html] || fields[:text]

        request(:post, "/sandbox/emails", Models::SandboxEmail, body: fields, request_options: request_options)
      end

      # Sends 1 to 100 emails in one request, validated together; each email is a Hash with the fields of {#send},
      # without `attachments` and `scheduled_at` (either raises ArgumentError before anything is sent).
      # Idempotent, like {#send}. `POST /emails/batch`
      def batch(emails, request_options: nil)
        raise ArgumentError, "emails must be an Array of Hashes" unless emails.is_a?(Array) && emails.all?(Hash)

        body = emails.map do |email|
          email = email.transform_keys(&:to_sym)
          permit(email, BATCH_PARAMS, required: %i[to])
          listed_recipients(email)
        end
        request(:post, "/emails/batch", Models::SendBatchResponse, body: body, idempotent: true,
                                                                   request_options: request_options)
      end

      # One page of sent emails, newest first, without content. `GET /emails`
      def list(request_options: nil, **query)
        request(:get, "/emails", Models::EmailList, query: permit(query, LIST_PARAMS), request_options: request_options)
      end

      # Every sent email from `after` on, fetching pages as you go: a lazy Enumerator (or, with a block, each one).
      def iterate(request_options: nil, **query, &)
        paginate("/emails", Models::EmailList, permit(query, LIST_PARAMS), request_options, &)
      end

      # An email with its content and delivery events. `GET /emails/{id}`
      def get(id, request_options: nil)
        request(:get, path("emails", id), Models::EmailDetail, request_options: request_options)
      end

      # Reschedules a scheduled email. `PATCH /emails/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("emails", id), Models::Email,
                body: permit(body, UPDATE_PARAMS, required: %i[scheduled_at]), request_options: request_options)
      end

      # Cancels a scheduled email. `POST /emails/{id}/cancel`
      def cancel(id, request_options: nil)
        request(:post, path("emails", id, "cancel"), Models::Email, request_options: request_options)
      end

      private

      # One address (a String) in `to`, `cc`, `bcc` or `reply_to` becomes an Array of one.
      def listed_recipients(email)
        RECIPIENTS.each_with_object(email.dup) do |key, out|
          out[key] = [out[key]] if out[key].is_a?(String)
        end
      end

      def encode_attachments(email, options)
        return email unless email[:attachments]
        raise InvalidAttachmentError, "attachments must be an Array." unless email[:attachments].is_a?(Array)

        timeout = @requester.timeout_for(options)
        attachments = email[:attachments].map do |item|
          Attachment.encode(item, timeout: timeout, transport: @requester.transport)
        end
        email.merge(attachments: attachments)
      end
    end
  end
end
