# frozen_string_literal: true

require "tmpdir"

RSpec.describe "connections to MySQL", :mysql do
  let(:model) do
    stub_const("IamAuthTestRecord", Class.new(ActiveRecord::Base) { self.abstract_class = true })
  end
  let(:issued) { [] }

  before do
    ActiveRecord::IamAuth.register_credentials_provider(:test, Object.new)
    ActiveRecord::IamAuth.token_generator = lambda do |**|
      issued << @password
      @password
    end
    rotate_password("first")
  end

  after { model.remove_connection }

  # Stands in for the expiry of a token: the previous one stops working.
  def rotate_password(password)
    @password ? MysqlServer.change_password(password) : MysqlServer.set_up(password)
    @password = password
  end

  %w[mysql2 trilogy].each do |adapter|
    context "with #{adapter}" do
      let(:config) do
        {
          adapter: adapter, host: MysqlServer::HOST, port: MysqlServer.port, database: MysqlServer::DATABASE,
          username: MysqlServer::USERNAME, encoding: "utf8mb4", pool: 3,
          iam_auth: { "region" => "us-east-1", "credentials" => "test" }
        }
      end

      it "logs in with the token over TLS" do
        model.establish_connection(config)
        cipher = model.connection_pool.with_connection do |c|
          c.select_rows("SHOW STATUS LIKE 'Ssl_cipher'")
        end
        expect(cipher.dig(0, 1)).not_to be_empty
      end

      it "gets a new token to reconnect" do
        model.establish_connection(config)
        model.connection_pool.with_connection do |connection|
          connection.select_value("SELECT 1")
          rotate_password("second")
          connection.reconnect!
          expect(connection.select_value("SELECT 1")).to eq(1)
        end
        expect(issued).to eq(%w[first second])
      end

      it "gets a new token when a dropped connection is restored by a query" do
        model.establish_connection(config)
        model.connection_pool.with_connection do |connection|
          id = connection.select_value("SELECT CONNECTION_ID()")
          connection.clean!
          rotate_password("second")
          MysqlServer.admin(MysqlServer.port) { |client| client.query("KILL #{id}") }
          connection.verify!
          expect(connection.select_value("SELECT 1")).to eq(1)
        end
        expect(issued).to eq(%w[first second])
      end

      it "gets a token for each connection of the pool" do
        model.establish_connection(config)
        connections = Array.new(3) do
          model.connection_pool.checkout.tap do |c|
            c.select_value("SELECT 1")
          end
        end
        connections.each { |c| model.connection_pool.checkin(c) }
        expect(issued.size).to eq(3)
      end

      it "does not keep the token in the configuration" do
        model.establish_connection(config)
        model.connection_pool.with_connection do |connection|
          connection.select_value("SELECT 1")
          expect(connection.instance_variable_get(:@config)).not_to have_key(:password)
        end
        expect(model.connection_db_config.configuration_hash).not_to have_key(:password)
      end

      it "leaves configurations without iam_auth alone" do
        model.establish_connection(config.except(:iam_auth).merge(password: @password))
        expect(model.connection_pool.with_connection do |c|
          c.select_value("SELECT 1")
        end).to eq(1)
        expect(issued).to be_empty
      end

      context "when the server does not support TLS" do
        before { MysqlServer.set_up("first", port: MysqlServer.port_without_tls) }

        def connect(ssl_mode)
          model.establish_connection(config.merge(port: MysqlServer.port_without_tls, ssl_mode: ssl_mode))
          model.connection_pool.with_connection { |c| c.select_value("SELECT 1") }
        end

        it "does not leave a cleartext connection open with ssl_mode: required" do
          expect { connect("required") }.to raise_error(ActiveRecord::ActiveRecordError, /SSL|TLS/i)
        end

        # InsecureConnectionError would mean that the client had already sent the token.
        %w[verify_ca verify_identity].each do |ssl_mode|
          it "gives up before sending the token with ssl_mode: #{ssl_mode}" do
            expect { connect(ssl_mode) }.to raise_error(ActiveRecord::ConnectionNotEstablished, /SSL|TLS/i)
          end
        end
      end

      it "dumps and loads the structure" do
        model.establish_connection(config)
        model.connection_pool.with_connection { |c| c.create_table(:dumped, force: true) }
        db_config = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "primary",
                                                                         config)

        Dir.mktmpdir do |dir|
          path = File.join(dir, "structure.sql")
          ActiveRecord::Tasks::DatabaseTasks.structure_dump(db_config, path)
          expect(File.read(path)).to include("CREATE TABLE `dumped`")

          model.connection_pool.with_connection { |c| c.drop_table(:dumped) }
          ActiveRecord::Tasks::DatabaseTasks.structure_load(db_config, path)
          expect(model.connection_pool.with_connection do |c|
            c.table_exists?(:dumped)
          end).to be(true)
        end
      end

      it "opens dbconsole with arguments the client can log in with" do
        db_config = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "primary",
                                                                         config)
        output = nil
        allow(db_config.adapter_class).to receive(:find_cmd_and_exec) do |commands, *arguments|
          output = IO.popen(
            [Array(commands).first, *arguments, "-N", "-e", "SELECT CURRENT_USER()"], &:read
          )
        end
        db_config.adapter_class.dbconsole(db_config)
        expect(output).to include(MysqlServer::USERNAME)
      end
    end
  end
end
