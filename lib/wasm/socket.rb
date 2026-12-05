# Playground-only stand-in: Ruby on Wasm has no sockets. Lets net/http and the API clients load; connecting raises.
class SocketError < StandardError; end

class BasicSocket < IO; end

class IPSocket < BasicSocket; end

class TCPSocket < IPSocket
  def self.open(*) = raise(SocketError, "no network in the playground")
  def self.new(*) = open
end

class Socket < BasicSocket
  def self.gethostname = "playground"
  def self.tcp(*) = raise(SocketError, "no network in the playground")
end
