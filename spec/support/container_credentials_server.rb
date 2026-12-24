# frozen_string_literal: true

require "aws-sdk-core"
require "json"
require "socket"

# Stands in for the container credentials endpoint of ECS, so that the tests cover how the
# credential chain of the AWS SDK reacts to its responses.
class ContainerCredentialsServer
  CREDENTIALS = { AccessKeyId: "AKIDCONTAINER", SecretAccessKey: "secret", Token: "token", Expiration: "2099-01-01T00:00:00Z" }.freeze

  attr_reader :requests

  def initialize
    @requests = 0
    @throttled = 0
  end

  # Responds to the next requests with 429.
  def throttle(count)
    @throttled = count
  end

  # Makes this endpoint the only source of credentials during the block.
  def with_environment
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new { loop { respond(server.accept) } }
    original = ENV.to_h
    ENV.delete_if { |name, _| name.start_with?("AWS_", "AMAZON_") }
    ENV.update(
      "AWS_CONTAINER_CREDENTIALS_FULL_URI" => "http://127.0.0.1:#{server.addr[1]}/credentials",
      "AWS_SHARED_CREDENTIALS_FILE" => File::NULL,
      "AWS_CONFIG_FILE" => File::NULL,
    )
    reload_shared_config
    yield
  ensure
    ENV.replace(original) if original
    reload_shared_config
    thread&.kill
    server&.close
  end

  private

  def reload_shared_config
    Aws.shared_config.fresh(config_enabled: Aws.shared_config.config_enabled?)
  end

  def respond(socket)
    until socket.gets.to_s.chomp.empty?; end
    @requests += 1
    status = "200 OK"
    body = CREDENTIALS.to_json
    if @requests <= @throttled
      status = "429 Too Many Requests"
      body = "You have reached maximum request limit"
    end
    socket.write("HTTP/1.1 #{status}\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
  ensure
    socket.close
  end
end
