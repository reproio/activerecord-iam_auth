# frozen_string_literal: true

require "activerecord-iam_auth"

Dir[File.join(__dir__, "support/**/*.rb")].each { |f| require f }

RSpec.configure do |config|
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |c| c.syntax = :expect }

  config.filter_run_excluding(:mysql) unless MysqlServer.configured?
  config.filter_run_excluding(:emulator) unless Emulator.configured?

  config.after do
    ActiveRecord::IamAuth.token_generator = nil
    ActiveRecord::IamAuth::Credentials.reset!
  end
end
