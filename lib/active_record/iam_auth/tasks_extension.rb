# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Prepended to ActiveRecord::Tasks::MySQLDatabaseTasks for structure_dump and structure_load.
    module TasksExtension
      private

      def prepare_command_options
        return super unless Config.enabled?(configuration_hash)

        CliOptions.new(configuration_hash).to_a
      end
    end
  end
end
