# frozen_string_literal: true

module Subflag
  module Targeting
    Flag        = Data.define(:id, :name, :value_type)
    FlagVariant = Data.define(:name, :value)

    FlagTargetingRule = Data.define(:variant, :segment, :percentage, :priority, :enabled) do
      def initialize(variant:, segment: nil, percentage: nil, priority: 0, enabled: true)
        super(variant: variant, segment: segment, percentage: percentage,
              priority: priority, enabled: enabled)
      end
    end

    FlagContextOverride = Data.define(:variant)

    EvaluationResult = Data.define(:variant, :reason, :matched_segment, :matched_rule) do
      def initialize(variant:, reason:, matched_segment: nil, matched_rule: nil)
        super(variant: variant, reason: reason,
              matched_segment: matched_segment, matched_rule: matched_rule)
      end
    end
  end
end
