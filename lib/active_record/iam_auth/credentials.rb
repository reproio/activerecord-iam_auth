# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    # Resolves the AWS credentials provider a token is signed with.
    module Credentials
      # Upper bounds in seconds of the wait before each retry, 7.5 seconds in total.
      RETRY_DELAYS = [0.5, 1, 2, 4].freeze
      # The SDK reads these to decide whether to ask the container credentials endpoint (ECS, EKS).
      CONTAINER_ENDPOINT_VARIABLES = %w[AWS_CONTAINER_CREDENTIALS_RELATIVE_URI AWS_CONTAINER_CREDENTIALS_FULL_URI].freeze

      @mutex = Mutex.new
      @registered = {}
      # Separate, so that registered providers stay available while the default one is being retried.
      @default_mutex = Mutex.new
      @default = nil
      @default_failures = 0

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
          # Without credentials: nil, building the client would fetch credentials only to discard them.
          sts_client(credentials: nil).config.region
        rescue Aws::Errors::MissingRegionError
          nil
        end

        def reset!
          @mutex.synchronize { @registered = {} }
          @default_mutex.synchronize { @default = nil }
        end

        private

        # Kept for the life of the process: the provider caches and refreshes the credentials
        # itself, so a new one per connection would hit the metadata endpoint every time.
        def default
          failures = @default_failures
          @default_mutex.synchronize do
            # A thread that waited while another one failed shares the failure. Retrying in turn
            # would make the last of n threads wait n times as long.
            @default ||= (resolve_default_with_retries if failures == @default_failures)
            return @default if @default

            @default_failures += 1 if failures == @default_failures
            raise CredentialsError, "no AWS credentials were found to generate an RDS auth token"
          end
        end

        # The container credentials endpoint limits the rate of requests, which processes started
        # together can exceed. The SDK does not retry it by default, and its own backoff has no
        # jitter, so those processes would collide again.
        def resolve_default_with_retries
          provider = resolve_default
          return provider if provider || !retry_default?

          RETRY_DELAYS.each do |delay|
            sleep(rand * delay)
            provider = resolve_default
            break if provider
          end
          provider
        end

        # The SDK reports a failed request and the absence of credentials alike, as nil. Only a
        # container is known to have credentials; elsewhere a retry would just delay the error.
        def retry_default?
          CONTAINER_ENDPOINT_VARIABLES.any? { |name| ENV.key?(name) } && !sdk_retries_configured?
        end

        # Retrying on top of the SDK would multiply the attempts the user asked for.
        def sdk_retries_configured?
          [Aws.config, Aws.config[:sts]].any? { |config| config&.key?(:instance_profile_credentials_retries) }
        end

        # The SDK's credential chain has no public entry point of its own; a client's
        # config is where the SDK exposes the result. No request is made to STS.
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
