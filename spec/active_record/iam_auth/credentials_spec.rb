# frozen_string_literal: true

require "aws-sdk-core"

RSpec.describe ActiveRecord::IamAuth::Credentials do
  around do |example|
    original = Aws.config.dup
    example.run
  ensure
    Aws.config.replace(original)
  end

  it "uses the credentials of the AWS SDK by default" do
    Aws.config.update(credentials: Aws::Credentials.new("AKIDEXAMPLE", "secret"), region: "us-east-1")
    expect(described_class.fetch.credentials.access_key_id).to eq("AKIDEXAMPLE")
  end

  it "resolves the default provider only once" do
    Aws.config.update(credentials: Aws::Credentials.new("AKIDEXAMPLE", "secret"), region: "us-east-1")
    expect(described_class.fetch).to equal(described_class.fetch)
  end

  it "raises when the AWS SDK has no credentials" do
    allow(Aws::STS::Client).to receive(:new).and_return(instance_double(Aws::STS::Client, config: Struct.new(:region, :credentials).new))
    expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
  end

  it "returns a registered provider" do
    provider = Object.new
    ActiveRecord::IamAuth.register_credentials_provider(:other, provider)
    expect(described_class.fetch("other")).to equal(provider)
  end

  it "raises for a name that is not registered" do
    expect { described_class.fetch("missing") }.to raise_error(ActiveRecord::IamAuth::ConfigurationError, /"missing"/)
  end
end
