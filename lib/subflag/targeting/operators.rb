# frozen_string_literal: true

module Subflag
  module Targeting
    module Operators
      class UnknownOperator < StandardError
        def initialize(operator)
          super("Unknown operator: #{operator.inspect}")
        end
      end

      module_function

      def match?(operator, attribute_value, condition_value)
        case operator
        when :equals     then attribute_value == condition_value
        when :not_equals then attribute_value != condition_value
        when :in         then condition_value.include?(attribute_value)
        when :not_in     then !condition_value.include?(attribute_value)
        when :contains
          attribute_value.is_a?(String) && attribute_value.include?(condition_value)
        when :not_contains
          attribute_value.is_a?(String) && !attribute_value.include?(condition_value)
        when :starts_with
          attribute_value.is_a?(String) && attribute_value.start_with?(condition_value)
        when :ends_with
          attribute_value.is_a?(String) && attribute_value.end_with?(condition_value)
        when :greater_than
          attribute_value.is_a?(Numeric) && attribute_value > condition_value
        when :less_than
          attribute_value.is_a?(Numeric) && attribute_value < condition_value
        when :greater_than_or_equal
          attribute_value.is_a?(Numeric) && attribute_value >= condition_value
        when :less_than_or_equal
          attribute_value.is_a?(Numeric) && attribute_value <= condition_value
        when :matches
          attribute_value.is_a?(String) && condition_value.match?(attribute_value)
        else
          raise UnknownOperator, operator
        end
      end
    end
  end
end
