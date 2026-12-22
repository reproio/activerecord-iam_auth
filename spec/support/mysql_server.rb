# frozen_string_literal: true

require "mysql2"

# The MySQL servers of compose.yml.
module MysqlServer
  HOST = ENV.fetch("MYSQL_HOST", "127.0.0.1")
  DATABASE = "iam_auth_test"
  USERNAME = "iam_auth_test"

  module_function

  def configured?
    ENV.key?("MYSQL_PORT")
  end

  def port
    Integer(ENV.fetch("MYSQL_PORT"))
  end

  def port_without_tls
    Integer(ENV.fetch("MYSQL_NO_TLS_PORT"))
  end

  def set_up(password, port: self.port)
    admin(port) do |client|
      client.query("CREATE DATABASE IF NOT EXISTS #{DATABASE}")
      client.query("DROP USER IF EXISTS '#{USERNAME}'@'%'")
      client.query("CREATE USER '#{USERNAME}'@'%' IDENTIFIED WITH mysql_native_password BY '#{password}'")
      client.query("GRANT ALL ON #{DATABASE}.* TO '#{USERNAME}'@'%'")
      client.query("GRANT PROCESS ON *.* TO '#{USERNAME}'@'%'")
    end
  end

  def change_password(password)
    admin(port) { |client| client.query("ALTER USER '#{USERNAME}'@'%' IDENTIFIED WITH mysql_native_password BY '#{password}'") }
  end

  def admin(port)
    client = Mysql2::Client.new(host: HOST, port: port, username: "root", password: ENV.fetch("MYSQL_ROOT_PASSWORD", "root"))
    yield client
  ensure
    client&.close
  end
end
