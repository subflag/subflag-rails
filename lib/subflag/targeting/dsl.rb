# frozen_string_literal: true

module Subflag
  module Targeting
    module DSL
      extend self

      STRING_OPS  = %i[contains not_contains starts_with ends_with].freeze
      NUMERIC_OPS = %i[greater_than less_than greater_than_or_equal less_than_or_equal].freeze
      ARRAY_OPS   = %i[in not_in].freeze
      ANY_OPS     = %i[equals not_equals].freeze
      REGEX_OPS   = %i[matches].freeze
      KNOWN_OPS   = (STRING_OPS + NUMERIC_OPS + ARRAY_OPS + ANY_OPS + REGEX_OPS).freeze

      def all_of(*conditions)
        AndRule.new(conditions: conditions)
      end

      def any_of(*conditions)
        OrRule.new(conditions: conditions)
      end

      def cond(attribute, operator, value)
        Condition.new(attribute: attribute, operator: operator, value: coerce_value(operator, value))
      end

      def ctx(targeting_key:, **attributes)
        Context.new(
          targeting_key: targeting_key,
          attributes: attributes.transform_keys(&:to_s),
        )
      end

      private

      def coerce_value(operator, value)
        case operator
        when *ANY_OPS     then value
        when *STRING_OPS  then expect_type!(operator, value, String)
        when *NUMERIC_OPS then expect_type!(operator, value, Numeric)
        when *ARRAY_OPS   then expect_type!(operator, value, Array)
        when *REGEX_OPS   then compile_regex(value)
        else raise ArgumentError, "Unknown operator: #{operator.inspect}"
        end
      end

      def expect_type!(operator, value, klass)
        return value if value.is_a?(klass)

        raise ArgumentError,
              "Operator #{operator.inspect} requires #{klass} value, got #{value.class}: #{value.inspect}"
      end

      def compile_regex(value)
        return value if value.is_a?(Regexp)

        Regexp.new(value)
      rescue RegexpError => e
        raise ArgumentError, "Operator :matches requires a valid regex pattern: #{e.message}"
      end
    end
  end
end
