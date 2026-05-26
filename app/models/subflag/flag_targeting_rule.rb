# frozen_string_literal: true

module Subflag
  class FlagTargetingRule < Record
    self.table_name = "subflag_flag_targeting_rules"

    belongs_to :flag, class_name: "Subflag::Flag", inverse_of: :targeting_rules
    belongs_to :variant, class_name: "Subflag::Variant"
    belongs_to :segment, class_name: "Subflag::Segment", inverse_of: :targeting_rules

    validates :priority, presence: true, numericality: { only_integer: true }
    validates :percentage,
              numericality: { only_integer: true, in: 0..100 },
              allow_nil: true
    validate :variant_belongs_to_same_flag

    def to_engine
      Targeting::FlagTargetingRule.new(
        variant: variant.to_engine,
        segment: segment.to_engine,
        percentage: percentage,
        priority: priority,
        enabled: enabled,
      )
    end

    private

    def variant_belongs_to_same_flag
      return if variant.nil? || flag_id.nil?
      return if variant.flag_id == flag_id

      errors.add(:variant, "must belong to the same flag as the rule")
    end
  end
end
