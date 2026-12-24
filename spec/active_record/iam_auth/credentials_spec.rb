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

  context "with the container credentials endpoint" do
    let(:endpoint) { ContainerCredentialsServer.new }
    let(:delays) { [] }

    around { |example| endpoint.with_environment { example.run } }

    before do
      allow(described_class).to receive(:sleep) { |seconds| delays << seconds }
      # The SDK warns about each failed request.
      allow_any_instance_of(Aws::ECSCredentials).to receive(:warn)
    end

    it "makes a single request when it succeeds" do
      expect(described_class.fetch.credentials.access_key_id).to eq("AKIDCONTAINER")
      expect(endpoint.requests).to eq(1)
      expect(delays).to be_empty
    end

    it "retries when the endpoint is throttled, and keeps the provider" do
      endpoint.throttle(2)
      provider = described_class.fetch
      expect(provider.credentials.access_key_id).to eq("AKIDCONTAINER")
      expect(described_class.fetch).to equal(provider)
      expect(endpoint.requests).to eq(3)
      expect(delays.size).to eq(2)
    end

    it "raises after the last retry" do
      endpoint.throttle(100)
      expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
      expect(endpoint.requests).to eq(5)
    end

    it "tries again on the next call after a failure" do
      endpoint.throttle(5)
      expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
      expect(described_class.fetch.credentials.access_key_id).to eq("AKIDCONTAINER")
    end

    it "waits for a random part of a growing delay" do
      endpoint.throttle(100)
      allow(described_class).to receive(:rand).and_return(0.5, 1.0, 0.25, 1.0)
      expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
      expect(delays).to eq([0.25, 1.0, 0.5, 4.0])
    end

    {
      "globally" => ->(retries) { { instance_profile_credentials_retries: retries } },
      "for STS" => ->(retries) { { sts: { instance_profile_credentials_retries: retries } } },
    }.each do |scope, config|
      it "leaves the retries to the SDK when they are configured #{scope}" do
        Aws.config.update(config.call(1))
        allow(Kernel).to receive(:sleep)
        endpoint.throttle(100)
        expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
        expect(endpoint.requests).to eq(2)
        expect(delays).to be_empty
      end
    end

    it "does not retry when the retries of the SDK are set to 0" do
      Aws.config.update(instance_profile_credentials_retries: 0)
      endpoint.throttle(100)
      expect { described_class.fetch }.to raise_error(ActiveRecord::IamAuth::CredentialsError)
      expect(endpoint.requests).to eq(1)
    end

    [nil, "eu-west-1"].each do |region|
      context "when the region of the AWS SDK is #{region.inspect}" do
        before { ENV["AWS_REGION"] = region }

        it "does not request credentials to find the region" do
          expect(described_class.default_region).to eq(region)
          expect(endpoint.requests).to eq(0)
        end

        it "makes a single request for the life of the process" do
          3.times { described_class.fetch }
          expect(endpoint.requests).to eq(1)
        end
      end
    end

    it "makes a single request for the tokens of several connections, including the lookup of the region" do
      ENV["AWS_REGION"] = "eu-west-1"
      config = { host: "db.internal", username: "app", iam_auth: true }
      passwords = Array.new(3) { ActiveRecord::IamAuth::Config.new(config).resolve[:password] }
      expect(passwords).to all(include("AKIDCONTAINER", "eu-west-1"))
      expect(endpoint.requests).to eq(1)
    end

    context "when another thread is retrying" do
      let(:retrying) { Queue.new }
      let(:resume) { Queue.new }

      before do
        allow(described_class).to receive(:sleep) do
          retrying << true
          resume.pop(timeout: 5)
        end
      end

      def fetch_in_thread
        Thread.new do
          described_class.fetch
        rescue ActiveRecord::IamAuth::CredentialsError => e
          e
        end
      end

      def fetch_from_two_threads
        first = fetch_in_thread
        retrying.pop(timeout: 5) || raise("the first thread did not start to retry")
        second = fetch_in_thread
        wait_until { second.stop? }
        yield if block_given?
        resume.close
        [first, second].map { |thread| thread.join(5)&.value || raise("a thread did not finish") }
      ensure
        [first, second].compact.each(&:kill)
      end

      def wait_until
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
        until yield
          raise "timed out" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

          sleep 0.001
        end
      end

      it "shares the provider" do
        endpoint.throttle(1)
        first, second = fetch_from_two_threads
        expect(first).to be_a(Aws::ECSCredentials)
        expect(second).to equal(first)
        expect(endpoint.requests).to eq(2)
      end

      it "shares the failure instead of retrying in turn" do
        endpoint.throttle(100)
        expect(fetch_from_two_threads).to all(be_a(ActiveRecord::IamAuth::CredentialsError))
        expect(endpoint.requests).to eq(5)
      end

      it "does not block registered providers" do
        endpoint.throttle(1)
        provider = Object.new
        fetch_from_two_threads do
          ActiveRecord::IamAuth.register_credentials_provider(:other, provider)
          expect(described_class.fetch("other")).to equal(provider)
        end
      end
    end
  end

  it "does not retry outside of a container" do
    allow(ENV).to receive(:key?).and_call_original
    described_class::CONTAINER_ENDPOINT_VARIABLES.each { |name| allow(ENV).to receive(:key?).with(name).and_return(false) }
    allow(Aws::STS::Client).to receive(:new).and_return(instance_double(Aws::STS::Client, config: Struct.new(:region, :credentials).new))
    expect(described_class).not_to receive(:sleep)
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
