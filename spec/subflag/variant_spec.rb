# frozen_string_literal: true

require "spec_helper"

RSpec.describe Subflag::Variant, :ar do
  def flag_with_type(type)
    Subflag::Flag.create!(
      key: "f_#{type}",
      name: "F #{type}",
      value_type: type,
      variants_attributes: [{ name: "seed", value: seed_for(type), is_default: true }]
    )
  end

  def seed_for(type)
    case type
    when "boolean" then true
    when "string"  then "s"
    when "integer" then 1
    when "double"  then 1.5
    when "object"  then { "a" => 1 }
    end
  end

  describe "value type matching" do
    %w[boolean string integer double object].each do |type|
      it "accepts a matching value for #{type}" do
        flag = flag_with_type(type)
        v = flag.variants.build(name: "second", value: seed_for(type))
        expect(v).to be_valid
      end

      it "rejects a non-matching value for #{type}" do
        flag = flag_with_type(type)
        bad = case type
              when "boolean" then "true"
              when "string"  then 1
              else "wrong"
              end
        v = flag.variants.build(name: "second", value: bad)
        expect(v).not_to be_valid
        expect(v.errors[:value]).to include(/must match flag value_type/)
      end
    end

    it "rejects nil values" do
      flag = flag_with_type("string")
      v = flag.variants.build(name: "second", value: nil)
      expect(v).not_to be_valid
      expect(v.errors[:value]).to include("can't be blank")
    end
  end

  describe "uniqueness" do
    it "requires variant names to be unique within a flag" do
      flag = flag_with_type("boolean")
      dup = flag.variants.build(name: "seed", value: false)
      expect(dup).not_to be_valid
      expect(dup.errors[:name]).to be_present
    end

    it "allows the same variant name across different flags" do
      flag_with_type("boolean")
      other = Subflag::Flag.new(key: "other", name: "Other", value_type: "boolean")
      other.variants.build(name: "seed", value: true, is_default: true)
      expect(other).to be_valid
    end
  end

  describe "#to_engine" do
    it "produces a Targeting::FlagVariant with the same name and value" do
      flag = flag_with_type("integer")
      engine_variant = flag.default_variant.to_engine
      expect(engine_variant).to be_a(Subflag::Targeting::FlagVariant)
      expect(engine_variant.name).to eq("seed")
      expect(engine_variant.value).to eq(1)
    end
  end
end
