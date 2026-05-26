# frozen_string_literal: true

module Subflag
  class Variant < Record
    self.table_name = "subflag_flag_variants"

    belongs_to :flag, class_name: "Subflag::Flag", inverse_of: :variants

    validates :name, presence: true, uniqueness: { scope: :flag_id }
    validate :value_present
    validate :value_matches_flag_value_type

    def to_engine
      Targeting::FlagVariant.new(name: name, value: value)
    end

    private

    def value_present
      errors.add(:value, "can't be blank") if value.nil?
    end

    def value_matches_flag_value_type
      return if flag.nil? || value.nil?
      return if value_matches_type?(flag.value_type)

      errors.add(:value, "must match flag value_type (#{flag.value_type})")
    end

    def value_matches_type?(type)
      case type
      when "boolean" then [true, false].include?(value)
      when "string"  then value.is_a?(String)
      when "integer" then value.is_a?(Integer) && ![true, false].include?(value)
      when "double"  then value.is_a?(Numeric) && ![true, false].include?(value)
      when "object"  then value.is_a?(Hash) || value.is_a?(Array)
      else false
      end
    end
  end
end
