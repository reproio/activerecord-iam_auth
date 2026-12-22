# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Resolves the AWS credentials provider a token is signed with.
    module Credentials
      @mutex = Mutex.new
      @registered = {}
      @default = nil

      class << self
        def register(name, provider)
          @mutex.synchronize { @registered[name.to_s] = provider }
        end

        def fetch(name = nil)
          return default if name.nil?

          @mutex.synchronize { @registered[name.to_s] } ||
            raise(ConfigurationError, "iam_auth.credentials: no credentials provider is registered as #{name.to_s.inspect}")
        end

        # The region the AWS SDK is configured with, or nil.
        def default_region
          sts_client.config.region
        rescue Aws::Errors::MissingRegionError
          nil
        end

        def reset!
          @mutex.synchronize do
            @registered = {}
            @default = nil
          end
        end

        private

        # Kept for the life of the process: the provider caches and refreshes the credentials
        # itself, so a new one per connection would hit the metadata endpoint every time.
        def default
          @mutex.synchronize do
            @default ||= resolve_default ||
              raise(CredentialsError, "no AWS credentials were found to generate an RDS auth token")
          end
        end

        # The SDK's credential chain has no public entry point of its own; a client's
        # config is where the SDK exposes the result. No request is made.
        def resolve_default
          # Credentials do not depend on the region, but the client refuses to be built without one.
          sts_client(region: default_region || "us-east-1").config.credentials
        end

        def sts_client(**)
          require "aws-sdk-core"
          Aws::STS::Client.new(**)
        end
      end
    end
  end
end
