# frozen_string_literal: true

require "uri"

module ActiveRecord
  module IamAuth
    # Builds the presigned URL that RDS accepts as a password.
    #
    # Equivalent to Aws::RDS::AuthTokenGenerator, which is not used because aws-sdk-rds
    # would load the whole RDS API definition for these few lines.
    class TokenGenerator
      # The longest lifetime RDS accepts. It only limits the login, not the established connection.
      EXPIRES_IN = 900

      def call(region:, endpoint:, username:, credentials_provider:)
        require "aws-sigv4"

        signer = Aws::Sigv4::Signer.new(service: "rds-db", region: region, credentials_provider: credentials_provider)
        query = URI.encode_www_form("Action" => "connect", "DBUser" => username)
        url = signer.presign_url(
          http_method: "GET",
          url: "https://#{endpoint}/?#{query}",
          body: "",
          expires_in: EXPIRES_IN,
        )
        url.to_s.delete_prefix("https://")
      end
    end
  end
end
