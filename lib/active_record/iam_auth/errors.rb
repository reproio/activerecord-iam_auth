# frozen_string_literal: true

module ActiveRecord
  module IamAuth
    class Error < ActiveRecord::ActiveRecordError; end

    # The database configuration cannot be used with IAM authentication.
    class ConfigurationError < Error; end

    # No AWS credentials were found to sign the token with.
    class CredentialsError < Error; end

    # The server accepted the connection without TLS.
    class InsecureConnectionError < Error; end
  end
end
