# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Prepended to the singleton class of the adapters.
    module DbconsoleExtension
      # The token is passed regardless of --include-password: there is no password to type in instead.
      def dbconsole(config, options = {})
        return super unless Config.enabled?(config.configuration_hash)

        # Rails 7.2 has no ActiveRecord.database_cli.
        commands = ActiveRecord.respond_to?(:database_cli) ? ActiveRecord.database_cli[:mysql] : %w[mysql mysql5]
        find_cmd_and_exec(commands, *CliOptions.new(config.configuration_hash).to_a, config.database)
      end
    end
  end
end
