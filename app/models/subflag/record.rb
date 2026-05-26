# frozen_string_literal: true

module Subflag
  class Record < ::ActiveRecord::Base
    self.abstract_class = true
  end
end
