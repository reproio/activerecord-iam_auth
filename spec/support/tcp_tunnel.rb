# frozen_string_literal: true

require "socket"

# Forwards a local port, so that the address to connect to differs from the database endpoint.
class TcpTunnel
  def self.open(host, port)
    tunnel = new(host, port)
    yield tunnel.port
  ensure
    tunnel&.close
  end

  attr_reader :port

  def initialize(host, port)
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new do
      loop { forward(@server.accept, TCPSocket.new(host, port)) }
    rescue IOError
      nil
    end
  end

  def close
    @server.close
    @thread.kill
  end

  private

  def forward(client, upstream)
    [[client, upstream], [upstream, client]].each do |from, to|
      Thread.new do
        IO.copy_stream(from, to)
      rescue SystemCallError, IOError
        nil
      ensure
        to.close unless to.closed?
      end
    end
  end
end
