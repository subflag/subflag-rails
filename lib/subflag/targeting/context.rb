# frozen_string_literal: true

module Subflag
  module Targeting
    Context = Data.define(:targeting_key, :attributes) do
      def initialize(targeting_key:, attributes: {})
        super(targeting_key: targeting_key, attributes: attributes || {})
      end
    end
  end
end
