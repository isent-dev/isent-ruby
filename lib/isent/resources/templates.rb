# frozen_string_literal: true

module Isent
  module Resources
    # `client.templates`: reusable email templates, by id or alias.
    class Templates < Resource
      CREATE_PARAMS = %i[name alias subject preview_text from reply_to html text variables].freeze
      UPDATE_PARAMS = CREATE_PARAMS

      # Every template, oldest first. `GET /templates`
      def list(request_options: nil)
        request(:get, "/templates", Models::TemplateList, request_options: request_options)
      end

      # Creates a draft. `POST /templates`
      #
      # `preview_text` is the preheader inbox lists show after the subject (sends add it to the top of the html,
      # hidden). Each of `variables` is `{ key:, type:, fallback:, required: }`: `type` is "string", "number", "url" or
      # "date", and `required: true` makes sends fail without it.
      def create(request_options: nil, **body)
        request(:post, "/templates", Models::Template, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                       request_options: request_options)
      end

      # By id or alias. `GET /templates/{id}`
      def get(id_or_alias, request_options: nil)
        request(:get, path("templates", id_or_alias), Models::Template, request_options: request_options)
      end

      # Changes the draft; `nil` clears `alias`, `preview_text`, `from`, `reply_to` and `text`. Setting `html` makes
      # the template an html template (`editor` "html"). `PATCH /templates/{id}`
      def update(id_or_alias, request_options: nil, **body)
        request(:patch, path("templates", id_or_alias), Models::Template, body: permit(body, UPDATE_PARAMS),
                                                                          request_options: request_options)
      end

      # `DELETE /templates/{id}`
      def delete(id_or_alias, request_options: nil)
        request(:delete, path("templates", id_or_alias), Models::DeletedObject, request_options: request_options)
      end

      # Publishes the draft as the version emails use. `POST /templates/{id}/publish`
      def publish(id_or_alias, request_options: nil)
        request(:post, path("templates", id_or_alias, "publish"), Models::Template, request_options: request_options)
      end
    end
  end
end
