# frozen_string_literal: true

require "aws-sdk-rds"
require "mysql2"

# A DB instance on AWS Emulator (https://github.com/aws/aws-emulator) with IAM authentication.
# The emulator is found through the environment variables its documentation tells to set.
module Emulator
  INSTANCE = "iam-auth-test"
  DATABASE = "app"
  USERNAME = "iamuser"
  MASTER = { username: "admin", password: "emulator-password" }.freeze

  module_function

  def configured?
    ENV.key?("AWS_ENDPOINT_URL")
  end

  def endpoint
    @endpoint ||= create_instance.tap { |endpoint| create_user(endpoint) }
  end

  def create_instance
    rds = Aws::RDS::Client.new(ssl_ca_bundle: ENV.fetch("AWS_CA_BUNDLE"))
    begin
      rds.create_db_instance(
        db_instance_identifier: INSTANCE,
        engine: "mysql",
        db_instance_class: "db.t3.micro",
        allocated_storage: 20,
        db_name: DATABASE,
        master_username: MASTER[:username],
        master_user_password: MASTER[:password],
        enable_iam_database_authentication: true,
      )
    rescue Aws::RDS::Errors::DBInstanceAlreadyExists
      # Left by the previous run against the same emulator.
    end
    rds.wait_until(:db_instance_available, { db_instance_identifier: INSTANCE }, delay: 1)
    rds.describe_db_instances(db_instance_identifier: INSTANCE).db_instances.first.endpoint
  end

  def create_user(endpoint)
    client = Mysql2::Client.new(host: endpoint.address, port: endpoint.port, ssl_mode: :required, **MASTER)
    client.query("CREATE USER IF NOT EXISTS '#{USERNAME}'@'%' IDENTIFIED WITH AWSAuthenticationPlugin AS 'RDS'")
    client.query("GRANT ALL ON #{DATABASE}.* TO '#{USERNAME}'@'%'")
  ensure
    client&.close
  end
end
