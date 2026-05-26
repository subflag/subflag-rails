# frozen_string_literal: true

module Subflag
  module Targeting
    module FlagEvaluator
      module_function

      def evaluate(flag:, context:, rules: [], override: nil)
        return EvaluationResult.new(variant: override.variant, reason: :override) if override

        context_key = context.targeting_key || "anonymous"

        rules
          .select(&:enabled)
          .sort_by { |r| -r.priority }
          .each do |rule|
            next if rule.segment && !Engine.evaluate_segment(rule.segment, context)
            next if rule.percentage && !Engine.percentage_rollout?(context_key, flag.id, rule.percentage)

            return EvaluationResult.new(
              variant: rule.variant,
              reason: reason_for(rule),
              matched_segment: rule.segment,
              matched_rule: rule,
            )
          end

        nil
      end

      def reason_for(rule)
        return :segment_match     if rule.segment
        return :percentage_rollout if rule.percentage

        :targeting_match
      end
    end
  end
end
