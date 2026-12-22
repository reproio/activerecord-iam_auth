# frozen_string_literal: true

require "open3"

module ActiveRecord
  module IamAuth
    # Builds the arguments of the mysql and mysqldump commands.
    #
    # Rails' own mapping is not reused because before 8.1 it is a literal inside the methods
    # that run the commands, which leaves no place to add an option.
    class CliOptions
      ARGUMENTS = {
        host: "--host",
        port: "--port",
        socket: "--socket",
        username: "--user",
        password: "--password",
        encoding: "--default-character-set",
        sslca: "--ssl-ca",
        ssl_ca: "--ssl-ca",
        sslcert: "--ssl-cert",
        ssl_cert: "--ssl-cert",
        sslcapath: "--ssl-capath",
        ssl_capath: "--ssl-capath",
        sslcipher: "--ssl-cipher",
        ssl_cipher: "--ssl-cipher",
        sslkey: "--ssl-key",
        ssl_key: "--ssl-key",
        ssl_crl: "--ssl-crl",
        ssl_crlpath: "--ssl-crlpath",
      }.freeze

      def initialize(config)
        @config = Config.new(config).resolve
      end

      def to_a
        ARGUMENTS.filter_map { |key, argument| "#{argument}=#{@config[key]}" if @config[key] } + tls_arguments
      end

      private

      def tls_arguments
        if mariadb_client?
          verify = @config[:ssl_mode] == "required" ? "--skip-ssl-verify-server-cert" : "--ssl-verify-server-cert"
          ["--ssl", verify]
        else
          ["--ssl-mode=#{@config[:ssl_mode].upcase}", "--enable-cleartext-plugin"]
        end
      end

      # The commands of both vendors go by the same names, but neither accepts the other's TLS options.
      def mariadb_client?
        output, = Open3.capture2e("mysql", "--version")
        output.match?(/mariadb/i)
      rescue SystemCallError
        false
      end
    end
  end
end
