# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Interprets a database configuration that has the `iam_auth` key.
    class Config
      DEFAULT_PORT = 3306
      OPTIONS = %w[region endpoint credentials].freeze
      TLS_MODES = %w[required verify_ca verify_identity].freeze
      REGION_PATTERNS = [
        /\.(?<region>[a-z]{2}(?:-[a-z]+)+-\d+)\.rds\.amazonaws\.com\z/,
        /\.rds\.(?<region>[a-z]{2}(?:-[a-z]+)+-\d+)\.amazonaws\.com\.cn\z/,
      ].freeze
      DISABLED_VALUES = [nil, false, "", "false", "0"].freeze

      class << self
        def enabled?(config)
          !DISABLED_VALUES.include?(config[:iam_auth])
        end
      end

      def initialize(config)
        @config = config
        @options = parse_options(config[:iam_auth])
        validate!
      end

      # A new Hash with the token as the password. The given config is left untouched so that
      # the token is never kept by the adapter and reused after it has expired.
      def resolve
        @config.except(:iam_auth).merge(password: token, ssl_mode: ssl_mode)
      end

      # Defaults to an encrypted connection without certificate verification, unless a CA is
      # configured: ignoring a CA the user went out of their way to set would be a silent downgrade.
      def ssl_mode
        @ssl_mode ||= normalize_ssl_mode(@config[:ssl_mode]) || (ca_configured? ? "verify_ca" : "required")
      end

      def region
        @region ||= @options["region"] || region_from_endpoint || Credentials.default_region ||
          raise(ConfigurationError, "iam_auth.region is required: it cannot be inferred from #{endpoint.inspect}")
      end

      # The host and port the token is signed for. RDS only accepts its own endpoint here,
      # so it differs from the host to connect to when that is a tunnel or a DNS alias.
      def endpoint
        @endpoint ||= begin
          value = @options["endpoint"] || @config[:host]
          raise ConfigurationError, "iam_auth requires host or iam_auth.endpoint to be set" if value.to_s.empty?

          value.to_s.match?(/:\d+\z/) ? value.to_s : "#{value}:#{@config[:port] || DEFAULT_PORT}"
        end
      end

      private

      def token
        IamAuth.token_generator.call(
          region: region,
          endpoint: endpoint,
          username: @config[:username].to_s,
          credentials_provider: Credentials.fetch(@options["credentials"]),
        )
      end

      def parse_options(value)
        case value
        when true, "true", "1" then {}
        when Hash
          options = value.transform_keys(&:to_s)
          unknown = options.keys - OPTIONS
          raise ConfigurationError, "unknown iam_auth option: #{unknown.join(', ')}" if unknown.any?

          options.reject { |_, v| v.to_s.empty? }
        else
          raise ConfigurationError, "iam_auth must be true or a mapping, got #{value.inspect}"
        end
      end

      def validate!
        raise ConfigurationError, "iam_auth requires username to be set" if @config[:username].to_s.empty?

        unless DISABLED_VALUES.include?(@config[:reconnect])
          raise ConfigurationError,
                "reconnect: true cannot be used with iam_auth: the client library would reconnect with an expired token"
        end

        ssl_mode
      end

      def normalize_ssl_mode(value)
        return if value.nil? || value == ""

        mode = value.to_s.downcase.delete_prefix("ssl_mode_")
        return mode if TLS_MODES.include?(mode)

        raise ConfigurationError,
              "ssl_mode: #{value} cannot be used with iam_auth: the token must not be sent in cleartext. Use one of #{TLS_MODES.join(', ')}"
      end

      def ca_configured?
        %i[sslca ssl_ca sslcapath ssl_capath].any? { |key| !@config[key].to_s.empty? }
      end

      def region_from_endpoint
        host = endpoint.sub(/:\d+\z/, "")
        REGION_PATTERNS.each do |pattern|
          match = pattern.match(host)
          return match[:region] if match
        end
        nil
      end
    end
  end
end
