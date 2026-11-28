class Shipyrd::Client
  attr_reader :host, :api_key, :logger, :valid_configuration

  ENV_VARS = %w[
    KAMAL_COMMAND
    KAMAL_DESTINATION
    KAMAL_HOSTS
    KAMAL_PERFORMER
    KAMAL_RECORDED_AT
    KAMAL_ROLE
    KAMAL_RUNTIME
    KAMAL_SERVICE_VERSION
    KAMAL_SUBCOMMAND
    KAMAL_VERSION
    SHIPYRD_API_KEY
    SHIPYRD_COMMAND
    SHIPYRD_COMMIT_MESSAGE
    SHIPYRD_DESTINATION
    SHIPYRD_HOST
    SHIPYRD_HOSTS
    SHIPYRD_PERFORMER
    SHIPYRD_RECORDED_AT
    SHIPYRD_ROLE
    SHIPYRD_RUNTIME
    SHIPYRD_SERVICE_VERSION
    SHIPYRD_SUBCOMMAND
    SHIPYRD_VERSION
  ].freeze

  class DestinationBlocked < StandardError; end

  # Raised by #lock and #unlock. Unlike #trigger, which logs a failure so a deploy
  # hook never breaks a deploy, these raise: the caller asked for a change and
  # needs to know whether it happened.
  class Error < StandardError
    attr_reader :status, :body

    def initialize(message = nil, status: nil, body: {})
      @status = status
      @body = body.is_a?(Hash) ? body : {}
      super(message || @body["error"] || "Shipyrd responded #{status}")
    end
  end

  # 401: the token is missing, unknown, or an application token. Locking needs a
  # user's API token, because the lock is attributed to that user.
  class Unauthorized < Error; end

  # 402: the application's organization has no active subscription.
  class SubscriptionRequired < Error
    def billing_url = body["billing_url"]
  end

  # 404: no such application, or no such destination on it. #code says which;
  # #destinations lists the application's destinations when it was the latter.
  class NotFound < Error
    def code = body["code"]

    def destinations = body["destinations"]
  end

  # 409: someone else holds the lock. Nothing was changed.
  class LockHeld < Error
    def locked_by = body["locked_by"]

    def locked_at = body["locked_at"]
  end

  # 422: the slug names an application in more than one of the user's
  # organizations. Pass organization_id; #organizations lists the candidates.
  class AmbiguousApplication < Error
    def organizations = body["organizations"]
  end

  class RateLimited < Error; end

  # A 5xx, a timeout, or no connection at all.
  class Unavailable < Error; end

  # A status or body this client does not know how to read.
  class UnexpectedResponse < Error; end

  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError].freeze

  def initialize(host: Shipyrd.configuration.host, api_key: Shipyrd.configuration.api_key, **options)
    @host = parse_host(host)
    @api_key = api_key
    @logger = options[:logger] || Shipyrd::Logger.new
    @valid_configuration = validate_configuration
  end

  def trigger(event)
    return false unless valid_configuration

    config = Shipyrd.configuration
    uri = URI("#{host}/deploys.json")
    headers = {
      "Content-Type": "application/json",
      "Authorization": "Bearer #{api_key}"
    }

    details = {
      deploy: {
        status: event,
        recorded_at: config.recorded_at,
        performer: performer,
        commit_message: config.commit_message || commit_message,
        version: config.version,
        service_version: config.service_version,
        hosts: config.hosts,
        command: config.command,
        subcommand: config.subcommand,
        role: config.role,
        destination: config.destination,
        runtime: config.runtime
      }
    }

    http = Net::HTTP.new(uri.host, uri.port)
    http.read_timeout = 5
    http.write_timeout = 5
    http.open_timeout = 5
    http.use_ssl = uri.scheme == "https"
    request = Net::HTTP::Post.new(uri.request_uri, headers)
    request.body = details.to_json

    response = http.request(request)

    if response.is_a?(Net::HTTPSuccess)
      logger.info "#{event} triggered successfully for #{details[:deploy][:service_version]}"
    elsif response.is_a?(Net::HTTPUnprocessableEntity)
      json_response = JSON.parse(response.body)

      if (lock = json_response.dig("errors", "lock"))
        raise DestinationBlocked, lock
      else
        logger.info "#{event} trigger failed with errors => #{json_response["errors"]}"
      end
    else
      logger.info "#{event} trigger failed with #{response.code}(#{response.message})"
    end
  rescue DestinationBlocked
    raise
  rescue => e
    logger.info "#{event} trigger failed with error => #{e}"
  end

  # Locks a destination as the user whose API token this client holds, so other
  # people cannot deploy it. Returns the destination's state as a Hash.
  #
  #   client = Shipyrd::Client.new(host: "https://api.shipyrd.io", api_key: user_token)
  #   client.lock(application: "shipyrd-web", destination: "production")
  #
  # application is the application's slug. destination is its name; nil or ""
  # mean the destination with a blank name. organization_id is only needed when
  # the slug exists in more than one of the user's organizations.
  #
  # Locking your own lock again is a no-op. Someone else's lock raises LockHeld.
  def lock(application:, destination: nil, organization_id: nil)
    change_lock(Net::HTTP::Put, application, destination, organization_id)
  end

  # Unlocks a destination the user locked. A destination that is not locked is a
  # no-op; someone else's lock raises LockHeld.
  def unlock(application:, destination: nil, organization_id: nil)
    change_lock(Net::HTTP::Delete, application, destination, organization_id)
  end

  def env
    ENV.slice(*ENV_VARS)
  end

  def performer
    github_username.empty? ? Shipyrd.configuration.performer : "https://github.com/#{github_username}"
  end

  def github_username
    `gh config get -h github.com username`.chomp
  rescue
    "" # gh config get returns an empty string when not set
  end

  def commit_message
    message = `git show -s --format=%s --no-show-signature`.chomp

    if message.length >= 90
      "#{message[0..90]}..."
    else
      message
    end
  end

  def validate_configuration
    valid_api_key?

    true
  rescue ArgumentError => e
    logger.info(e.to_s)

    false
  end

  def valid_api_key?
    raise ArgumentError, "ENV['SHIPYRD_API_KEY'] is not configured, disabling" unless api_key

    true
  end

  def parse_host(host)
    return "https://hooks.shipyrd.io" if host.nil?
    return host if host.start_with?("https://", "http://")

    "https://#{host}"
  end

  private

  def change_lock(request_class, application, destination, organization_id)
    raise ArgumentError, "an API key is required to lock or unlock" unless api_key

    uri = URI("#{host}/api/applications/#{escape(application)}/destinations/#{escape(destination_segment(destination))}/lock")
    uri.query = URI.encode_www_form(organization_id: organization_id) if organization_id

    request = request_class.new(uri.request_uri, {
      "Accept" => "application/json",
      "Authorization" => "Bearer #{api_key}"
    })

    read(perform(uri, request))
  end

  def perform(uri, request)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 5
    http.read_timeout = 5
    http.write_timeout = 5
    http.request(request)
  rescue *NETWORK_ERRORS => e
    raise Unavailable.new("Shipyrd could not be reached: #{e.class}")
  end

  def read(response)
    status = response.code.to_i
    body = parse_body(response)

    case status
    when 200..299
      return body if body.is_a?(Hash)

      raise UnexpectedResponse.new("Shipyrd responded #{status} without a JSON object", status: status)
    when 401 then raise Unauthorized.new(status: status, body: body)
    when 402 then raise SubscriptionRequired.new(status: status, body: body)
    when 404 then raise NotFound.new(status: status, body: body)
    when 409 then raise LockHeld.new(status: status, body: body)
    when 422
      raise AmbiguousApplication.new(status: status, body: body) if body.is_a?(Hash) && body["code"] == "ambiguous_application"

      raise UnexpectedResponse.new(status: status, body: body)
    when 429 then raise RateLimited.new(status: status, body: body)
    when 500..599 then raise Unavailable.new(status: status, body: body)
    else raise UnexpectedResponse.new(status: status, body: body)
    end
  end

  def parse_body(response)
    return nil if response.body.nil? || response.body.empty?

    JSON.parse(response.body)
  rescue JSON::ParserError
    nil
  end

  # The API names the blank destination "default".
  def destination_segment(destination)
    (destination.nil? || destination.to_s.empty?) ? "default" : destination.to_s
  end

  # Percent-encodes one path segment. Not URI.encode_www_form_component, which
  # writes a space as "+", and that is a literal plus in a path.
  def escape(segment)
    segment.to_s.gsub(/[^a-zA-Z0-9_.~-]/) { |char| char.bytes.map { |byte| format("%%%02X", byte) }.join }
  end
end
