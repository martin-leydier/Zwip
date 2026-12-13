class JsonLogHandler < Kemal::BaseLogHandler
  @builder = JSON::Builder.new STDOUT
  @all_headers : Bool
  @log_headers : Array(String)
  @lock = Mutex.new

  def initialize
    @builder.indent = "\t" unless Settings.kemal_env == "production"
    @all_headers = Settings.log_headers.any? { |e| e == "*" }
    @log_headers = Settings.log_headers
  end

  private def emit
    @lock.synchronize do
      @builder.document do
        @builder.object do
          @builder.field "time", Time.local.to_s("%Y-%m-%dT%H:%M:%S.%L%:z")
          yield
        end
      end
      STDOUT << '\n'
      STDOUT.flush
    end
  end

  def call(context : HTTP::Server::Context)
    elapsed = Time.measure { call_next(context) }
    emit do
      log_http_context context
      @builder.field "status", context.response.status_code
      @builder.field "duration", elapsed.total_nanoseconds.to_i64
    end
    context
  end

  # Only used to log Kemal's log, we chomp the last line feed
  def write(message : String)
    emit do
      @builder.field "message", message.chomp
    end
  end

  # Used by JsonLogBackend: entries of crystal's Log (Kemal's own messages & errors)
  def write_entry(entry : ::Log::Entry)
    emit do
      @builder.field "level", entry.severity.label.downcase
      @builder.field "source", entry.source unless entry.source.empty?
      @builder.field "message", entry.message
      if ex = entry.exception
        @builder.field "exception", ex.inspect_with_backtrace
      end
    end
  end

  # Used by zwip's log() helper function
  def write_msg(message, context : HTTP::Server::Context? = nil)
    emit do
      @builder.field "message", message
      log_http_context context unless context.nil?
    end
  end

  # Tries to guess the request client's IP, based on headers & request address
  # does not trust headers unless specified in Settings
  private def request_ip(request) : String
    if Settings.trust_headers_ip
      hdr = request.headers.fetch("X-Real-Ip", nil)
      return hdr unless hdr.nil?

      hdr = request.headers.fetch("X-Forwarded-For", nil)
      return hdr.split(',')[-1].strip unless hdr.nil?
    end
    ip_port = request.remote_address
    return "unknown" if ip_port.nil? || !ip_port.responds_to? :address

    return ip_port.address
  end

  # Log misc http values
  private def log_http_context(env : HTTP::Server::Context)
    @builder.field "src", request_ip(env.request)
    @builder.field "method", env.request.method
    @builder.field "uri", env.request.resource
    @builder.field "headers" do
      if @all_headers
        env.request.headers.to_json(@builder)
      else
        @builder.object do
          @log_headers.each do |h|
            @builder.field h, env.request.headers.fetch(h, nil)
          end
        end
      end
    end
  end
end

# adapater for crystal's stdlib logger
class JsonLogBackend < Log::Backend
  def initialize(@handler : JsonLogHandler)
    super(:direct)
  end

  def write(entry : Log::Entry)
    @handler.write_entry(entry)
  end
end
