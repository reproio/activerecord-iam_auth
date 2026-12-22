# frozen_string_literal: true

require "active_support"
require "active_support/lazy_load_hooks"
require "active_record"

require_relative "iam_auth/version"
require_relative "iam_auth/errors"
require_relative "iam_auth/credentials"
require_relative "iam_auth/token_generator"
require_relative "iam_auth/config"
require_relative "iam_auth/cli_options"
require_relative "iam_auth/adapter_extension"
require_relative "iam_auth/dbconsole_extension"
require_relative "iam_auth/tasks_extension"

module ActiveRecord
  # Connects Active Record to Amazon RDS / Aurora with IAM database authentication.
  # Enabled per database by the `iam_auth` key of the database configuration.
  module IamAuth
    class << self
      # Object responding to `call(region:, endpoint:, username:, credentials_provider:)`
      # and returning the token to log in with.
      attr_writer :token_generator

      def token_generator
        @token_generator ||= TokenGenerator.new
      end

      # Makes a credentials provider selectable with `iam_auth: { credentials: <name> }`.
      def register_credentials_provider(name, provider)
        Credentials.register(name, provider)
      end
    end
  end
end

# Hooked here rather than in a Railtie so that tools which load Active Record without Rails,
# such as the ridgepole CLI, only need to require this gem.
ActiveSupport.on_load(:active_record_mysql2adapter) do
  singleton_class.prepend(ActiveRecord::IamAuth::AdapterExtension::Mysql2)
  singleton_class.prepend(ActiveRecord::IamAuth::DbconsoleExtension)
end

ActiveSupport.on_load(:active_record_trilogyadapter) do
  singleton_class.prepend(ActiveRecord::IamAuth::AdapterExtension::Trilogy)
  singleton_class.prepend(ActiveRecord::IamAuth::DbconsoleExtension)
end

ActiveSupport.on_load(:active_record) do
  ActiveRecord::Tasks::MySQLDatabaseTasks.prepend(ActiveRecord::IamAuth::TasksExtension)
end
