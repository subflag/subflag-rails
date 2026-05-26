# frozen_string_literal: true

require "spec_helper"

RSpec.describe Subflag::FlagTargetingRule, :ar do
  def setup
    flag = Subflag::Flag.create!(
      key: "checkout", name: "Checkout", value_type: "boolean",
      variants_attributes: [
        { name: "on",  value: true,  is_default: true },
        { name: "off", value: false, is_default: false },
      ],
    )
    segment = Subflag::Segment.create!(
      key: "team", name: "Team",
      conditions: { "type" => "condition", "attribute" => "role", "operator" => "equals", "value" => "admin" },
    )
    [flag, segment]
  end

  describe "validations" do
    it "requires the variant to belong to the same flag as the rule" do
      flag, segment = setup
      other = Subflag::Flag.create!(
        key: "other", name: "Other", value_type: "boolean",
        variants_attributes: [{ name: "x", value: true, is_default: true }],
      )
      rule = flag.targeting_rules.build(variant: other.default_variant, segment: segment, priority: 0)
      expect(rule).not_to be_valid
      expect(rule.errors[:variant]).to be_present
    end

    it "requires percentage in 0..100 when set" do
      flag, segment = setup
      rule = flag.targeting_rules.build(
        variant: flag.default_variant, segment: segment, priority: 0, percentage: 150,
      )
      expect(rule).not_to be_valid
      expect(rule.errors[:percentage]).to be_present
    end

    it "allows percentage to be nil" do
      flag, segment = setup
      rule = flag.targeting_rules.build(
        variant: flag.default_variant, segment: segment, priority: 0,
      )
      expect(rule).to be_valid
    end
  end

  describe "foreign-key cascade behavior" do
    it "cascades on flag delete" do
      flag, segment = setup
      flag.targeting_rules.create!(variant: flag.default_variant, segment: segment, priority: 0)
      expect { flag.destroy }.to change(Subflag::FlagTargetingRule, :count).by(-1)
    end

    it "restricts segment delete when referenced" do
      flag, segment = setup
      flag.targeting_rules.create!(variant: flag.default_variant, segment: segment, priority: 0)
      expect { segment.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "restricts variant delete when referenced" do
      flag, segment = setup
      variant = flag.variants.find_by(name: "off")
      flag.targeting_rules.create!(variant: variant, segment: segment, priority: 0)
      expect { variant.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end

  describe "#to_engine" do
    it "produces a Targeting::FlagTargetingRule with nested engine objects" do
      flag, segment = setup
      rule = flag.targeting_rules.create!(
        variant: flag.default_variant, segment: segment,
        percentage: 50, priority: 100, enabled: true,
      )

      engine_rule = rule.to_engine
      expect(engine_rule).to be_a(Subflag::Targeting::FlagTargetingRule)
      expect(engine_rule.variant).to be_a(Subflag::Targeting::FlagVariant)
      expect(engine_rule.segment).to be_a(Subflag::Targeting::Segment)
      expect(engine_rule.percentage).to eq(50)
      expect(engine_rule.priority).to eq(100)
      expect(engine_rule.enabled).to be(true)
    end
  end
end
