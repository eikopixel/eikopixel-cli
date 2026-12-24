# frozen_string_literal: true

module Eikopixel
  # Raised when the raster surface cannot be built or read: carries the
  # Eikopixel::LossReport describing the loss.
  class LossError < StandardError
    attr_reader :report

    def initialize(message = nil, report = nil)
      @report = report
      super(message || report&.to_s)
    end
  end
end
