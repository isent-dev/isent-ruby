# frozen_string_literal: true

require "socket"
require "timeout"

module IsentTest
  # Starts a Prism mock from the workspace's locked node_modules/.bin/prism unless ISENT_CONTRACT_URL is set.
  module Prism
    SPEC = File.expand_path("../../openapi/isent.openapi.json", __dir__)
    LOCAL_BIN = File.expand_path("../../tests/contract/prism/node_modules/.bin/prism", __dir__)

    module_function

    def find_prism
      LOCAL_BIN if File.file?(LOCAL_BIN) && File.executable?(LOCAL_BIN)
    end

    def with_mock
      url = ENV.fetch("ISENT_CONTRACT_URL", nil)
      return yield(url) if url && !url.empty?

      bin = find_prism
      unless bin
        raise "No Prism mock: run `bun install --frozen-lockfile` at the repository root or set ISENT_CONTRACT_URL."
      end

      port = free_port
      log = File.expand_path("../../prism.log", __dir__)
      cmd = [bin, "mock", "-h", "127.0.0.1", "-p", port.to_s, SPEC]
      pid = Process.spawn(*cmd, out: log, err: log, pgroup: true)
      begin
        wait_for(port)
        yield "http://127.0.0.1:#{port}"
      ensure
        Process.kill("TERM", -pid)
        Process.wait(pid)
      end
    end

    def free_port
      server = TCPServer.new("127.0.0.1", 0)
      server.addr[1]
    ensure
      server&.close
    end

    def wait_for(port, seconds = 120)
      Timeout.timeout(seconds) do
        loop do
          TCPSocket.new("127.0.0.1", port).close
          return
        rescue SystemCallError
          sleep 0.5
        end
      end
    end
  end
end
