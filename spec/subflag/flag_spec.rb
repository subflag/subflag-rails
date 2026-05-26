# frozen_string_literal: true

require "spec_helper"

RSpec.describe Subflag::Flag, :ar do
  def build_flag(**attrs)
    Subflag::Flag.new(
      { key: "checkout", name: "Checkout", value_type: "boolean" }.merge(attrs),
    )
  end

  def with_variants(flag, *variants)
    variants.each { |v| flag.variants.build(**v) }
    flag
  end

  describe "validations" do
    it "requires a key in snake_case_lower format" do
      flag = build_flag(key: "Bad-Key")
      with_variants(flag, { name: "on", value: true, is_default: true })
      expect(flag).not_to be_valid
      expect(flag.errors[:key]).to be_present
    end

    it "requires a value_type from the allowed set" do
      flag = build_flag(value_type: "datetime")
      with_variants(flag, { name: "on", value: true, is_default: true })
      expect(flag).not_to be_valid
      expect(flag.errors[:value_type]).to be_present
    end

    it "requires at least one variant" do
      flag = build_flag
      expect(flag).not_to be_valid
      expect(flag.errors[:variants]).to include("must have at least one variant")
    end

    it "requires exactly one default variant" do
      flag = build_flag
      with_variants(flag,
                    { name: "on",  value: true,  is_default: false },
                    { name: "off", value: false, is_default: false })
      expect(flag).not_to be_valid
      expect(flag.errors[:variants]).to include("must have a default variant")
    end

    it "rejects more than one default variant" do
      flag = build_flag
      with_variants(flag,
                    { name: "on",  value: true,  is_default: true },
                    { name: "off", value: false, is_default: true })
      expect(flag).not_to be_valid
      expect(flag.errors[:variants]).to include("must have exactly one default variant")
    end

    it "enforces unique key across flags" do
      build_flag.tap do |f|
        with_variants(f, { name: "on", value: true, is_default: true })
        f.save!
      end
      dup = build_flag
      with_variants(dup, { name: "on", value: true, is_default: true })
      expect(dup).not_to be_valid
      expect(dup.errors[:key]).to be_present
    end

    it "is valid with a default variant" do
      flag = build_flag
      with_variants(flag,
                    { name: "on",  value: true,  is_default: true },
                    { name: "off", value: false, is_default: false })
      expect(flag).to be_valid
    end
  end

  describe "associations" do
    let(:flag) do
      build_flag.tap do |f|
        with_variants(f,
                      { name: "on",  value: true,  is_default: true },
                      { name: "off", value: false, is_default: false })
        f.save!
      end
    end

    it "exposes default_variant via the is_default flag" do
      expect(flag.default_variant.name).to eq("on")
    end

    it "destroys variants when the flag is deleted (FK CASCADE)" do
      flag # eager-create before measuring
      expect { flag.destroy }.to change(Subflag::Variant, :count).by(-2)
    end

    it "orders targeting_rules by priority descending" do
      segment = Subflag::Segment.create!(
        key: "s1", name: "S1",
        conditions: { "type" => "condition", "attribute" => "x", "operator" => "equals", "value" => "y" },
      )
      variant = flag.default_variant
      flag.targeting_rules.create!(variant: variant, segment: segment, priority: 10)
      flag.targeting_rules.create!(variant: variant, segment: segment, priority: 30)
      flag.targeting_rules.create!(variant: variant, segment: segment, priority: 20)

      expect(flag.targeting_rules.reload.map(&:priority)).to eq([30, 20, 10])
    end
  end

  describe "#to_engine" do
    it "produces a Targeting::Flag value object with symbolized value_type" do
      flag = build_flag(value_type: "string")
      with_variants(flag, { name: "default", value: "v", is_default: true })
      flag.save!

      engine_flag = flag.to_engine
      expect(engine_flag).to be_a(Subflag::Targeting::Flag)
      expect(engine_flag.value_type).to eq(:string)
      expect(engine_flag.name).to eq(flag.name)
    end
  end
end
