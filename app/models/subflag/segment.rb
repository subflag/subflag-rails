# frozen_string_literal: true

module Subflag
  class Segment < Record
    self.table_name = "subflag_segments"

    KEY_FORMAT = /\A[a-z0-9_]+\z/

    has_many :targeting_rules,
             class_name: "Subflag::FlagTargetingRule",
             foreign_key: :segment_id,
             inverse_of: :segment

    validates :key,
              presence: true,
              uniqueness: true,
              length: { maximum: 255 },
              format: { with: KEY_FORMAT }
    validates :name, presence: true
    validates :conditions, presence: true
    validate :conditions_tree_is_valid

    def to_engine
      Targeting::Segment.new(name: name, rules: build_engine_node(conditions))
    end

    private

    def build_engine_node(node)
      node = node.deep_stringify_keys if node.respond_to?(:deep_stringify_keys)
      raise ArgumentError, "conditions node must be a Hash" unless node.is_a?(Hash)

      case node["type"]
      when "and"
        Targeting::AndRule.new(conditions: child_nodes(node).map { |c| build_engine_node(c) })
      when "or"
        Targeting::OrRule.new(conditions: child_nodes(node).map { |c| build_engine_node(c) })
      when "condition"
        Targeting::DSL.cond(node["attribute"], node["operator"].to_sym, node["value"])
      else
        raise ArgumentError, "unknown conditions node type: #{node["type"].inspect}"
      end
    end

    def child_nodes(node)
      children = node["conditions"]
      raise ArgumentError, "#{node["type"]} node must have an array of conditions" unless children.is_a?(Array)

      children
    end

    def conditions_tree_is_valid
      return if conditions.blank?

      build_engine_node(conditions)
    rescue ArgumentError => e
      errors.add(:conditions, e.message)
    end
  end
end
