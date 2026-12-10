# frozen_string_literal: true

module Isent
  # The API's objects, one class per schema of the OpenAPI document.
  module Models
    # What a delete returns: `object` is the kind of object deleted.
    class DeletedObject < Model
      attribute :object
      attribute :id
      attribute :deleted, :boolean
    end

    # A name and value attached to an email.
    class EmailTag < Model
      attribute :name
      attribute :value
    end
  end
end
