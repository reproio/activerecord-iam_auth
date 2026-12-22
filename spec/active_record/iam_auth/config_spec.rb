# frozen_string_literal: true

RSpec.describe ActiveRecord::IamAuth::Config do
  let(:host) { "db.cluster-abc.ap-northeast-1.rds.amazonaws.com" }
  let(:base) { { host: host, username: "app", iam_auth: true } }
  let(:generator) { ->(**args) { args } }

  before { ActiveRecord::IamAuth.token_generator = generator }

  describe ".enabled?" do
    [true, "true", { "region" => "us-east-1" }].each do |value|
      it "is true for #{value.inspect}" do
        expect(described_class.enabled?(iam_auth: value)).to be(true)
      end
    end

    [nil, false, "false", "0", ""].each do |value|
      it "is false for #{value.inspect}" do
        expect(described_class.enabled?(iam_auth: value)).to be(false)
      end
    end

    it "is false without the key" do
      expect(described_class.enabled?({})).to be(false)
    end
  end

  describe "#region" do
    {
      "db.abc.us-west-2.rds.amazonaws.com" => "us-west-2",
      "db.cluster-ro-abc.us-gov-west-1.rds.amazonaws.com" => "us-gov-west-1",
      "db.abc.rds.cn-north-1.amazonaws.com.cn" => "cn-north-1",
    }.each do |name, region|
      it "is taken from #{name}" do
        expect(described_class.new(base.merge(host: name)).region).to eq(region)
      end
    end

    it "is taken from the endpoint rather than the host to connect to" do
      config = described_class.new(base.merge(host: "db.internal", iam_auth: { endpoint: "#{host}:3306" }))
      expect(config.region).to eq("ap-northeast-1")
    end

    it "prefers the explicit option" do
      expect(described_class.new(base.merge(iam_auth: { "region" => "eu-west-1" })).region).to eq("eu-west-1")
    end

    it "falls back to the region of the AWS SDK" do
      allow(ActiveRecord::IamAuth::Credentials).to receive(:default_region).and_return("sa-east-1")
      expect(described_class.new(base.merge(host: "db.internal")).region).to eq("sa-east-1")
    end

    it "raises when no region is found" do
      allow(ActiveRecord::IamAuth::Credentials).to receive(:default_region).and_return(nil)
      expect { described_class.new(base.merge(host: "db.internal")).region }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /iam_auth.region is required/)
    end
  end

  describe "#endpoint" do
    it "is the host with the default port" do
      expect(described_class.new(base).endpoint).to eq("#{host}:3306")
    end

    it "is the host with the configured port" do
      expect(described_class.new(base.merge(port: 3307)).endpoint).to eq("#{host}:3307")
    end

    it "keeps the port of the option, not that of the tunnel" do
      config = described_class.new(base.merge(host: "127.0.0.1", port: 13_306, iam_auth: { endpoint: "#{host}:3306" }))
      expect(config.endpoint).to eq("#{host}:3306")
    end

    it "raises when there is neither host nor endpoint" do
      expect { described_class.new(base.except(:host)).endpoint }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /host or iam_auth.endpoint/)
    end
  end

  describe "#ssl_mode" do
    it "is required by default" do
      expect(described_class.new(base).ssl_mode).to eq("required")
    end

    %i[sslca ssl_ca sslcapath ssl_capath].each do |key|
      it "is verify_ca when #{key} is set" do
        expect(described_class.new(base.merge(key => "/ca.pem")).ssl_mode).to eq("verify_ca")
      end
    end

    it "keeps an explicit required even when a CA is set" do
      expect(described_class.new(base.merge(sslca: "/ca.pem", ssl_mode: :required)).ssl_mode).to eq("required")
    end

    [:verify_identity, "VERIFY_IDENTITY", "SSL_MODE_VERIFY_IDENTITY"].each do |value|
      it "accepts #{value.inspect}" do
        expect(described_class.new(base.merge(ssl_mode: value)).ssl_mode).to eq("verify_identity")
      end
    end

    [:disabled, "preferred", "SSL_MODE_DISABLED", "typo"].each do |value|
      it "rejects #{value.inspect}" do
        expect { described_class.new(base.merge(ssl_mode: value)) }
          .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /ssl_mode/)
      end
    end
  end

  describe "#resolve" do
    let(:generator) { ->(username:, endpoint:, **) { "token for #{username} at #{endpoint}" } }

    before { ActiveRecord::IamAuth.register_credentials_provider(:test, Object.new) }

    it "replaces the password with the token and drops iam_auth" do
      config = base.merge(password: "ignored", iam_auth: { credentials: "test" })
      expect(described_class.new(config).resolve)
        .to eq(host: host, username: "app", password: "token for app at #{host}:3306", ssl_mode: "required")
    end

    it "does not modify the given config" do
      config = base.merge(iam_auth: { credentials: "test" }).freeze
      expect { described_class.new(config).resolve }.not_to(change { config })
    end
  end

  describe "invalid configurations" do
    it "rejects reconnect: true" do
      expect { described_class.new(base.merge(reconnect: true)) }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /reconnect/)
    end

    it "rejects a missing username" do
      expect { described_class.new(base.except(:username)) }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /username/)
    end

    it "rejects unknown options" do
      expect { described_class.new(base.merge(iam_auth: { regoin: "us-east-1" })) }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /regoin/)
    end

    it "rejects a value that is neither a flag nor a mapping" do
      expect { described_class.new(base.merge(iam_auth: "yes please")) }
        .to raise_error(ActiveRecord::IamAuth::ConfigurationError, /true or a mapping/)
    end
  end
end
