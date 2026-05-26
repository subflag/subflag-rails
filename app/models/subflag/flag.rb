# frozen_string_literal: true

module Subflag
  class Flag < Record
    self.table_name = "subflag_flags"

    VALUE_TYPES = %w[boolean string integer double object].freeze
    KEY_FORMAT = /\A[a-z0-9_]+\z/

    has_many :variants,
             class_name: "Subflag::Variant",
             foreign_key: :flag_id,
             inverse_of: :flag
    has_many :targeting_rules,
             -> { order(priority: :desc) },
             class_name: "Subflag::FlagTargetingRule",
             foreign_key: :flag_id,
             inverse_of: :flag
    has_one :default_variant,
            -> { where(is_default: true) },
            class_name: "Subflag::Variant",
            foreign_key: :flag_id,
            inverse_of: :flag

    accepts_nested_attributes_for :variants, allow_destroy: true

    validates :key,
              presence: true,
              uniqueness: true,
              length: { maximum: 255 },
              format: { with: KEY_FORMAT }
    validates :name, presence: true
    validates :value_type, presence: true, inclusion: { in: VALUE_TYPES }
    validate :must_have_at_least_one_variant
    validate :must_have_exactly_one_default_variant

    def to_engine
      Targeting::Flag.new(id: id, name: name, value_type: value_type.to_sym)
    end

    private

    def active_variants
      variants.reject(&:marked_for_destruction?)
    end

    def must_have_at_least_one_variant
      return if active_variants.any?

      errors.add(:variants, "must have at least one variant")
    end

    def must_have_exactly_one_default_variant
      default_count = active_variants.count(&:is_default?)
      return if default_count == 1

      message = default_count.zero? ? "must have a default variant" : "must have exactly one default variant"
      errors.add(:variants, message)
    end
  end
end
