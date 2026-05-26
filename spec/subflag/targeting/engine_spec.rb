# frozen_string_literal: true

require "subflag/targeting"
require "securerandom"

RSpec.describe Subflag::Targeting::Engine do
  include Subflag::Targeting::DSL

  Segment = Subflag::Targeting::Segment unless defined?(Segment)

  def segment_with(rules)
    Segment.new(name: "test-segment", rules: rules)
  end

  describe ".evaluate_segment" do
    # ============================================================
    # AND / OR rules
    # ============================================================

    context "AND rule" do
      let(:segment) do
        segment_with(
          all_of(
            cond("email",   :ends_with, "@example.com"),
            cond("country", :equals,    "US"),
          ),
        )
      end

      it "matches when all conditions match" do
        context = ctx(targeting_key: "user-123", email: "alice@example.com", country: "US")
        expect(described_class.evaluate_segment(segment, context)).to be true
      end

      it "fails when any condition does not match" do
        context = ctx(targeting_key: "user-123", email: "alice@example.com", country: "CA")
        expect(described_class.evaluate_segment(segment, context)).to be false
      end
    end

    context "OR rule" do
      let(:segment) do
        segment_with(
          any_of(
            cond("email", :ends_with, "@example.com"),
            cond("email", :ends_with, "@test.com"),
          ),
        )
      end

      it "matches when any condition matches" do
        context = ctx(targeting_key: "user-123", email: "alice@example.com")
        expect(described_class.evaluate_segment(segment, context)).to be true
      end

      it "fails when no conditions match" do
        context = ctx(targeting_key: "user-123", email: "alice@other.com")
        expect(described_class.evaluate_segment(segment, context)).to be false
      end
    end

    # ============================================================
    # Operators — one positive + one negative per operator
    # ============================================================

    describe "operators" do
      shared_examples "matches/no-match" do |attr, operator, value, matching_value, non_matching_value|
        let(:segment) { segment_with(all_of(cond(attr, operator, value))) }

        it "matches when attribute satisfies operator" do
          expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", attr.to_sym => matching_value))).to be true
        end

        it "does not match when attribute fails operator" do
          expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", attr.to_sym => non_matching_value))).to be false
        end
      end

      describe "EQUALS"     do include_examples "matches/no-match", "tier", :equals,     "premium", "premium", "basic" end
      describe "NOT_EQUALS" do include_examples "matches/no-match", "tier", :not_equals, "basic",   "premium", "basic" end
      describe "IN"         do include_examples "matches/no-match", "country", :in,     %w[US CA UK], "CA", "FR" end
      describe "NOT_IN"     do include_examples "matches/no-match", "country", :not_in, %w[CN RU],     "US", "CN" end
      describe "CONTAINS"     do include_examples "matches/no-match", "email", :contains,     "@example", "alice@example.com", "bob@test.com" end
      describe "NOT_CONTAINS" do include_examples "matches/no-match", "email", :not_contains, "spam",     "alice@example.com", "spam@test.com" end
      describe "STARTS_WITH" do include_examples "matches/no-match", "userId", :starts_with, "admin-", "admin-123", "user-456" end
      describe "ENDS_WITH"   do include_examples "matches/no-match", "email",  :ends_with,   "@example.com", "alice@example.com", "bob@test.com" end
      describe "GREATER_THAN" do include_examples "matches/no-match", "age", :greater_than, 18, 25, 15 end
      describe "LESS_THAN"    do include_examples "matches/no-match", "age", :less_than,    65, 30, 70 end

      describe "GREATER_THAN_OR_EQUAL" do
        let(:segment) { segment_with(all_of(cond("age", :greater_than_or_equal, 18))) }

        it "matches when equal"   do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 18))).to be true  end
        it "matches when greater" do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 25))).to be true  end
        it "fails when less"      do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 15))).to be false end
      end

      describe "LESS_THAN_OR_EQUAL" do
        let(:segment) { segment_with(all_of(cond("age", :less_than_or_equal, 65))) }

        it "matches when equal" do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 65))).to be true  end
        it "matches when less"  do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 30))).to be true  end
        it "fails when greater" do expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", age: 70))).to be false end
      end

      describe "MATCHES" do
        let(:segment) { segment_with(all_of(cond("email", :matches, '^[a-z]+@example\.com$'))) }

        it "matches when attribute satisfies regex" do
          expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", email: "alice@example.com"))).to be true
        end

        it "does not match when attribute fails regex" do
          expect(described_class.evaluate_segment(segment, ctx(targeting_key: "u", email: "Alice@example.com"))).to be false
        end

        it "raises ArgumentError at construction for invalid regex pattern" do
          expect { cond("email", :matches, "[invalid(regex") }.to raise_error(ArgumentError, /valid regex pattern/)
        end
      end
    end

    # ============================================================
    # Edge cases
    # ============================================================

    describe "edge cases" do
      it "returns false when context has no attributes" do
        segment = segment_with(all_of(cond("email", :equals, "test@example.com")))
        context = Subflag::Targeting::Context.new(targeting_key: "user-123", attributes: nil)
        expect(described_class.evaluate_segment(segment, context)).to be false
      end

      it "returns false when required attribute is missing" do
        segment = segment_with(all_of(cond("email", :equals, "test@example.com")))
        context = ctx(targeting_key: "user-123", country: "US")
        expect(described_class.evaluate_segment(segment, context)).to be false
      end

      it "with empty AND rule returns true (vacuous)" do
        segment = segment_with(all_of)
        context = ctx(targeting_key: "user-123")
        expect(described_class.evaluate_segment(segment, context)).to be true
      end

      it "with empty OR rule returns false" do
        segment = segment_with(any_of)
        context = ctx(targeting_key: "user-123")
        expect(described_class.evaluate_segment(segment, context)).to be false
      end
    end
  end

  # ================================================================
  # Percentage rollout
  # ================================================================

  describe ".percentage_rollout?" do
    let(:flag_id) { SecureRandom.uuid }

    it "returns consistent results for the same context" do
      results = Array.new(3) { described_class.percentage_rollout?("user-123", flag_id, 50) }
      expect(results.uniq.size).to eq(1)
    end

    it "returns boolean results regardless of flag" do
      flag_a = SecureRandom.uuid
      flag_b = SecureRandom.uuid
      result_a = described_class.percentage_rollout?("user-123", flag_a, 50)
      result_b = described_class.percentage_rollout?("user-123", flag_b, 50)
      expect([true, false]).to include(result_a, result_b)
    end

    it "excludes all contexts at 0%" do
      expect(described_class.percentage_rollout?("user-123", flag_id, 0)).to be false
    end

    it "includes all contexts at 100%" do
      expect(described_class.percentage_rollout?("user-123", flag_id, 100)).to be true
    end

    it "raises ArgumentError for invalid percentages" do
      expect { described_class.percentage_rollout?("u", flag_id, -1)  }.to raise_error(ArgumentError)
      expect { described_class.percentage_rollout?("u", flag_id, 101) }.to raise_error(ArgumentError)
    end

    it "distributes contexts approximately evenly at 50%" do
      included = (1..1000).count { |i| described_class.percentage_rollout?("user-#{i}", flag_id, 50) }
      expect(included).to be_between(450, 550)
    end
  end
end
