# frozen_string_literal: true

require "subflag/targeting"
require "securerandom"

RSpec.describe Subflag::Targeting::FlagEvaluator do
  include Subflag::Targeting::DSL

  T = Subflag::Targeting unless defined?(T)

  let(:flag)           { T::Flag.new(id: SecureRandom.uuid, name: "test-flag", value_type: :boolean) }
  let(:true_variant)   { T::FlagVariant.new(name: "true",  value: true) }
  let(:false_variant)  { T::FlagVariant.new(name: "false", value: false) }

  describe ".evaluate" do
    # ============================================================
    # Basic — no rules / no match
    # ============================================================

    it "returns nil when no targeting rules" do
      context = ctx(targeting_key: "user-123")
      result = described_class.evaluate(flag: flag, context: context, rules: [])
      expect(result).to be_nil
    end

    # Skipped (Kotlin: `evaluateFlag returns null when flag has no variants`):
    # Ruby uses direct object refs from rules, so a flag-without-variants is
    # representationally identical to a flag-with-no-rules. Already covered above.

    # ============================================================
    # Context overrides (highest priority)
    # ============================================================

    it "applies context override over all targeting rules" do
      rule = T::FlagTargetingRule.new(variant: true_variant, percentage: 100, priority: 100)
      override = T::FlagContextOverride.new(variant: false_variant)

      result = described_class.evaluate(
        flag: flag, context: ctx(targeting_key: "u"),
        rules: [rule], override: override,
      )

      expect(result.variant).to eq(false_variant)
      expect(result.reason).to eq(:override)
      expect(result.matched_segment).to be_nil
      expect(result.matched_rule).to be_nil
    end

    # Skipped (Kotlin: `evaluateFlag ignores override with non-existent variant ID`):
    # Stale variant references are a DB-integrity concern, not an engine concern.
    # In Ruby the override holds a direct ref to a FlagVariant — "non-existent"
    # has no representation in pure Ruby.

    # ============================================================
    # Segment-based targeting
    # ============================================================

    let(:example_users_segment) do
      T::Segment.new(name: "example-users", rules: all_of(cond("email", :ends_with, "@example.com")))
    end

    it "matches segment and returns correct variant" do
      rule = T::FlagTargetingRule.new(variant: false_variant, segment: example_users_segment, priority: 100)
      context = ctx(targeting_key: "user-123", email: "alice@example.com")

      result = described_class.evaluate(flag: flag, context: context, rules: [rule])

      expect(result.variant).to eq(false_variant)
      expect(result.reason).to eq(:segment_match)
      expect(result.matched_segment).to eq(example_users_segment)
      expect(result.matched_rule).to eq(rule)
    end

    it "skips segment rule when segment doesn't match" do
      rule = T::FlagTargetingRule.new(variant: false_variant, segment: example_users_segment, priority: 100)
      context = ctx(targeting_key: "user-123", email: "alice@other.com")

      result = described_class.evaluate(flag: flag, context: context, rules: [rule])

      expect(result).to be_nil
    end

    # ============================================================
    # Percentage rollout
    # ============================================================

    it "applies percentage rollout with consistent hashing for same context" do
      rule = T::FlagTargetingRule.new(variant: false_variant, percentage: 50, priority: 100)
      context = ctx(targeting_key: "user-123")

      results = Array.new(3) { described_class.evaluate(flag: flag, context: context, rules: [rule]) }
      variants = results.map { |r| r&.variant }

      expect(variants.uniq.size).to eq(1)
    end

    it "with 0% percentage excludes all contexts" do
      rule = T::FlagTargetingRule.new(variant: false_variant, percentage: 0, priority: 100)
      result = described_class.evaluate(flag: flag, context: ctx(targeting_key: "u"), rules: [rule])
      expect(result).to be_nil
    end

    it "with 100% percentage includes all contexts" do
      rule = T::FlagTargetingRule.new(variant: false_variant, percentage: 100, priority: 100)
      result = described_class.evaluate(flag: flag, context: ctx(targeting_key: "u"), rules: [rule])

      expect(result.variant).to eq(false_variant)
      expect(result.reason).to eq(:percentage_rollout)
      expect(result.matched_rule).to eq(rule)
    end

    # ============================================================
    # Combined segment + percentage
    # ============================================================

    it "requires both segment match AND percentage rollout when both specified" do
      rule = T::FlagTargetingRule.new(
        variant: false_variant, segment: example_users_segment, percentage: 100, priority: 100,
      )

      matches = ctx(targeting_key: "user-123", email: "alice@example.com")
      result_match = described_class.evaluate(flag: flag, context: matches, rules: [rule])

      expect(result_match.variant).to eq(false_variant)
      expect(result_match.reason).to eq(:segment_match) # segment takes naming precedence

      no_match = ctx(targeting_key: "user-456", email: "bob@other.com")
      expect(described_class.evaluate(flag: flag, context: no_match, rules: [rule])).to be_nil
    end

    # ============================================================
    # Priority ordering
    # ============================================================

    it "evaluates rules in priority order (highest first)" do
      high = T::FlagTargetingRule.new(variant: false_variant, percentage: 100, priority: 200)
      low  = T::FlagTargetingRule.new(variant: true_variant,  percentage: 100, priority: 100)

      # Pass in wrong order — evaluator sorts
      result = described_class.evaluate(flag: flag, context: ctx(targeting_key: "u"), rules: [low, high])

      expect(result.variant).to eq(false_variant)
      expect(result.matched_rule).to eq(high)
    end

    it "skips disabled rules" do
      disabled = T::FlagTargetingRule.new(variant: false_variant, percentage: 100, priority: 200, enabled: false)
      enabled  = T::FlagTargetingRule.new(variant: true_variant,  percentage: 100, priority: 100, enabled: true)

      result = described_class.evaluate(flag: flag, context: ctx(targeting_key: "u"), rules: [disabled, enabled])

      expect(result.variant).to eq(true_variant)
      expect(result.matched_rule).to eq(enabled)
    end

    it "returns first matching rule (highest priority wins)" do
      segment = T::Segment.new(name: "has-email", rules: all_of(cond("email", :contains, "@")))

      rule1 = T::FlagTargetingRule.new(variant: false_variant, segment: segment, priority: 200)
      rule2 = T::FlagTargetingRule.new(variant: true_variant,  segment: segment, priority: 100)

      context = ctx(targeting_key: "user-123", email: "alice@example.com")
      result = described_class.evaluate(flag: flag, context: context, rules: [rule1, rule2])

      expect(result.variant).to eq(false_variant)
      expect(result.matched_rule).to eq(rule1)
    end

    # ============================================================
    # Edge cases
    # ============================================================

    it "handles missing context attributes gracefully" do
      rule = T::FlagTargetingRule.new(variant: false_variant, segment: example_users_segment, priority: 100)
      context = T::Context.new(targeting_key: "user-123", attributes: nil)

      result = described_class.evaluate(flag: flag, context: context, rules: [rule])
      expect(result).to be_nil
    end

    it "falls back to 'anonymous' when targeting_key is nil (percentage rollout)" do
      rule = T::FlagTargetingRule.new(variant: false_variant, percentage: 100, priority: 100)
      context = T::Context.new(targeting_key: nil, attributes: {})

      result = described_class.evaluate(flag: flag, context: context, rules: [rule])

      expect(result.variant).to eq(false_variant)
    end

    # Skipped (Kotlin: `evaluateFlag skips rule when variant ID not found`):
    # Same reason as the override variant test above — no representation in pure Ruby.
  end
end
