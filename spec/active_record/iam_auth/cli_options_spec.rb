# frozen_string_literal: true

RSpec.describe ActiveRecord::IamAuth::CliOptions do
  subject(:arguments) { described_class.new(config).to_a }

  let(:config) do
    { host: "db.example", port: 3307, username: "app", encoding: "utf8mb4", iam_auth: { region: "us-east-1", credentials: "test" } }
  end
  let(:connection_arguments) do
    %w[--host=db.example --port=3307 --user=app --password=the-token --default-character-set=utf8mb4]
  end

  before do
    ActiveRecord::IamAuth.register_credentials_provider(:test, Object.new)
    ActiveRecord::IamAuth.token_generator = ->(**) { "the-token" }
    allow(Open3).to receive(:capture2e).with("mysql", "--version").and_return([version, nil])
  end

  context "with the MySQL client" do
    let(:version) { "mysql  Ver 8.4.3 for Linux on x86_64 (MySQL Community Server - GPL)" }

    it "passes the token and requires TLS" do
      expect(arguments).to eq(connection_arguments + %w[--ssl-mode=REQUIRED --enable-cleartext-plugin])
    end

    %i[sslca ssl_ca].each do |key|
      it "passes the CA given as #{key}" do
        config[key] = "/ca.pem"
        expect(arguments).to include("--ssl-ca=/ca.pem", "--ssl-mode=VERIFY_CA")
      end
    end
  end

  context "with the MariaDB client" do
    let(:version) { "mysql from 11.8.9-MariaDB, client 15.2 for debian-linux-gnu (x86_64)" }

    it "turns off the verification that is on by default" do
      expect(arguments).to eq(connection_arguments + %w[--ssl --skip-ssl-verify-server-cert])
    end

    it "keeps the verification when a CA is set" do
      config[:sslca] = "/ca.pem"
      expect(arguments).to include("--ssl-ca=/ca.pem", "--ssl", "--ssl-verify-server-cert")
    end
  end
end
