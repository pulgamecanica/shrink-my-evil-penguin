ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "test_helpers/session_test_helper"

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)

    fixtures :all

    def with_env(vars)
      old = vars.keys.to_h { [ _1, ENV[_1] ] }
      vars.each { ENV[_1] = _2 }
      yield
    ensure
      old.each { ENV[_1] = _2 }
    end
  end
end
