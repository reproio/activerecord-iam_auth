# frozen_string_literal: true

RSpec.describe "IAM authentication on AWS Emulator", :emulator do
  let(:model) do
    stub_const("IamAuthTestRecord", Class.new(ActiveRecord::Base) { self.abstract_class = true })
  end
  let(:published) do
    "#{Emulator.endpoint.address}:#{Emulator.endpoint.port}"
  end

  after { model.remove_connection }

  def current_user(config)
    model.establish_connection(config)
    model.connection_pool.with_connection do |c|
      c.select_value("SELECT CURRENT_USER()")
    end
  end

  %w[mysql2 trilogy].each do |adapter|
    context "with #{adapter}" do
      let(:config) do
        {
          adapter: adapter, host: Emulator.endpoint.address, port: Emulator.endpoint.port,
          database: Emulator::DATABASE, username: Emulator::USERNAME, iam_auth: true
        }
      end

      it "logs in with the credentials of the AWS SDK" do
        expect(current_user(config)).to start_with("#{Emulator::USERNAME}@")
      end

      it "logs in through a tunnel when the endpoint is given" do
        TcpTunnel.open(Emulator.endpoint.address,
                       Emulator.endpoint.port) do |port|
          expect(current_user(config.merge(port: port,
                                           iam_auth: { "endpoint" => published })))
            .to start_with("#{Emulator::USERNAME}@")
        end
      end

      it "is denied through a tunnel when the token is signed for the tunnel" do
        TcpTunnel.open(Emulator.endpoint.address,
                       Emulator.endpoint.port) do |port|
          expect do
            current_user(config.merge(port: port))
          end.to raise_error(ActiveRecord::DatabaseConnectionError)
        end
      end

      it "is denied with a token for another region" do
        expect do
          current_user(config.merge(iam_auth: { "region" => "eu-west-1" }))
        end
          .to raise_error(ActiveRecord::DatabaseConnectionError)
      end

      it "opens dbconsole with arguments the client can log in with" do
        db_config = ActiveRecord::DatabaseConfigurations::HashConfig.new(
          "test", "primary", config
        )
        output = nil
        allow(db_config.adapter_class).to receive(:find_cmd_and_exec) do |commands, *arguments|
          output = IO.popen(
            [Array(commands).first, *arguments, "-N", "-e", "SELECT CURRENT_USER()"], &:read
          )
        end
        db_config.adapter_class.dbconsole(db_config)
        expect(output).to include("#{Emulator::USERNAME}@")
      end
    end
  end
end
