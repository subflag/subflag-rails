# frozen_string_literal: true

require "murmurhash3"

module Subflag
  module Targeting
    module Engine
      module_function

      def evaluate_segment(segment, context)
        evaluate_rule(segment.rules, context)
      end

      def evaluate_rule(rule, context)
        case rule
        in AndRule(conditions:)
          conditions.all? { |c| evaluate_rule(c, context) }
        in OrRule(conditions:)
          conditions.any? { |c| evaluate_rule(c, context) }
        in Condition(attribute:, operator:, value:)
          attribute_value = (context.attributes || {})[attribute]
          return false if attribute_value.nil?

          Operators.match?(operator, attribute_value, value)
        end
      end

      def percentage_rollout?(context_key, flag_id, percentage)
        raise ArgumentError, "Percentage must be between 0 and 100" unless (0..100).cover?(percentage)
        return false if percentage.zero?
        return true if percentage == 100

        bucket = MurmurHash3::V32.str_hash("#{context_key}:#{flag_id}") % 100
        bucket < percentage
      end
    end
  end
end
