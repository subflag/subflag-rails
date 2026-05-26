# frozen_string_literal: true

require "spec_helper"

RSpec.describe Subflag::Segment, :ar do
  let(:simple_tree) do
    { "type" => "condition", "attribute" => "role", "operator" => "equals", "value" => "admin" }
  end

  let(:nested_tree) do
    {
      "type" => "and",
      "conditions" => [
        { "type" => "condition", "attribute" => "email", "operator" => "ends_with", "value" => "@company.com" },
        {
          "type" => "or",
          "conditions" => [
            { "type" => "condition", "attribute" => "role", "operator" => "equals", "value" => "admin" },
            { "type" => "condition", "attribute" => "plan", "operator" => "in", "value" => ["pro", "team"] },
          ],
        },
      ],
    }
  end

  describe "validations" do
    it "requires a key in snake_case_lower format" do
      seg = Subflag::Segment.new(key: "Bad Key", name: "x", conditions: simple_tree)
      expect(seg).not_to be_valid
      expect(seg.errors[:key]).to be_present
    end

    it "enforces unique key" do
      Subflag::Segment.create!(key: "team", name: "Team", conditions: simple_tree)
      dup = Subflag::Segment.new(key: "team", name: "Team 2", conditions: simple_tree)
      expect(dup).not_to be_valid
    end

    it "rejects an unknown conditions node type" do
      bad = { "type" => "nope", "conditions" => [] }
      seg = Subflag::Segment.new(key: "x", name: "X", conditions: bad)
      expect(seg).not_to be_valid
      expect(seg.errors[:conditions].join).to match(/unknown conditions node type/)
    end

    it "rejects a composite node without a conditions array" do
      bad = { "type" => "and" }
      seg = Subflag::Segment.new(key: "x", name: "X", conditions: bad)
      expect(seg).not_to be_valid
      expect(seg.errors[:conditions].join).to match(/array of conditions/)
    end

    it "accepts a well-formed nested tree" do
      seg = Subflag::Segment.new(key: "team", name: "Team", conditions: nested_tree)
      expect(seg).to be_valid
    end
  end

  describe "#to_engine" do
    it "builds a Condition leaf via DSL.cond" do
      seg = Subflag::Segment.create!(key: "admins", name: "Admins", conditions: simple_tree)
      engine = seg.to_engine
      expect(engine).to be_a(Subflag::Targeting::Segment)
      expect(engine.rules).to be_a(Subflag::Targeting::Condition)
      expect(engine.rules.operator).to eq(:equals)
    end

    it "builds nested AndRule/OrRule trees" do
      seg = Subflag::Segment.create!(key: "team", name: "Team", conditions: nested_tree)
      tree = seg.to_engine.rules

      expect(tree).to be_a(Subflag::Targeting::AndRule)
      expect(tree.conditions.first).to be_a(Subflag::Targeting::Condition)
      expect(tree.conditions.last).to be_a(Subflag::Targeting::OrRule)
      expect(tree.conditions.last.conditions.map(&:class))
        .to all(eq(Subflag::Targeting::Condition))
    end

    it "round-trips through the engine evaluator" do
      seg = Subflag::Segment.create!(key: "team", name: "Team", conditions: nested_tree)
      ctx = Subflag::Targeting::DSL.ctx(
        targeting_key: "u1",
        email: "lucas@company.com",
        role: "admin",
        plan: "free",
      )
      expect(Subflag::Targeting::Engine.evaluate_segment(seg.to_engine, ctx)).to be(true)
    end
  end
end
