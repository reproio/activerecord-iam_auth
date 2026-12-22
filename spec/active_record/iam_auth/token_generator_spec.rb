# frozen_string_literal: true

require "aws-sdk-rds"

RSpec.describe ActiveRecord::IamAuth::TokenGenerator do
  let(:credentials) { Aws::Credentials.new("AKIDEXAMPLE", "secret", "session/token+==") }

  it "generates the same token as the AWS SDK" do
    now = Time.utc(2026, 1, 2, 3, 4, 5)
    allow(Time).to receive(:now).and_return(now)

    token = described_class.new.call(
      region: "ap-northeast-1", endpoint: "db.example:3306", username: "app+user@x", credentials_provider: credentials,
    )

    expect(token).to eq(
      Aws::RDS::AuthTokenGenerator.new(credentials: credentials).auth_token(
        region: "ap-northeast-1", endpoint: "db.example:3306", user_name: "app+user@x", expires_in: 900,
      ),
    )
  end
end
