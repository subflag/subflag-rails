# frozen_string_literal: true

module Subflag
  module Targeting
    Condition = Data.define(:attribute, :operator, :value)
    AndRule   = Data.define(:conditions)
    OrRule    = Data.define(:conditions)
  end
end
