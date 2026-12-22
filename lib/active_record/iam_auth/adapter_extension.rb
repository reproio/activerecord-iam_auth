# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Prepended to the singleton class of the adapters. Both the first connection and every
    # reconnection go through `new_client`, so each of them logs in with a fresh token.
    module AdapterExtension
      module Mysql2
        def new_client(config)
          return super unless Config.enabled?(config)

          resolved = Config.new(config).resolve
          resolved[:enable_cleartext_plugin] = true
          # MariaDB Connector/C verifies the host name whenever a CA is set, so nothing stricter is
          # asked for here. With verify_ca, however, it falls back to cleartext if the server has no TLS.
          resolved[:ssl_mode] = "verify_identity" if resolved[:ssl_mode] == "verify_ca" && mariadb_connector?

          client = super(resolved)
          ensure_encrypted!(client)
          client
        end

        private

        # MariaDB Connector/C treats ssl_mode: required as a preference and connects without
        # an error to a server that has no TLS.
        def ensure_encrypted!(client)
          return if client.ssl_cipher

          client.close
          raise InsecureConnectionError, "the server does not support TLS, which iam_auth requires"
        end

        # Connector/C 3.x reports its own version, older ones that of the MariaDB server they came with.
        def mariadb_connector?
          id = ::Mysql2::Client.info[:id]
          id.between?(30_000, 39_999) || id >= 100_000
        end
      end

      module Trilogy
        MINIMUM_VERSION = Gem::Version.new("2.8.0")

        def new_client(config)
          return super unless Config.enabled?(config)

          if Gem::Version.new(::Trilogy::VERSION) < MINIMUM_VERSION
            raise ConfigurationError, "iam_auth requires trilogy #{MINIMUM_VERSION} or later for mysql_clear_password support"
          end

          super(Config.new(config).resolve.merge(enable_cleartext_plugin: true))
        end
      end
    end
  end
end
