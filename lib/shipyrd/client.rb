module Shipyrd
  class Client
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

    # Raised by #request, so by everything built on it, like Shipyrd::Destination.
    # Unlike #trigger, which logs a failure so a deploy hook never breaks a deploy,
    # a request raises: the caller asked for something and needs to know whether it
    # happened. #body is the API's JSON error body, which says what went wrong.
    class Error < StandardError
      attr_reader :status, :body

      def initialize(message = nil, status: nil, body: {})
        @status = status
        @body = body.is_a?(Hash) ? body : {}
        super(message || @body["error"] || "Shipyrd responded #{status}")
      end
    end

    # 401: the token is missing, unknown, or not the kind this request needs.
    class Unauthorized < Error; end

    class NotFound < Error; end

    # 409
    class Conflict < Error; end

    # 422
    class UnprocessableEntity < Error; end

    # A 422 from a create: what Shipyrd would not save. #errors is Shipyrd's
    # answer, by attribute, e.g. {"slug" => ["has already been taken"]}, and the
    # message puts it in a sentence.
    class Invalid < UnprocessableEntity
      WHOLE_RECORD = %w[base error].freeze

      def initialize(status: nil, body: {})
        problems = body.flat_map do |attribute, messages|
          next Array(messages) if WHOLE_RECORD.include?(attribute.to_s)

          Array(messages).map { |message| "#{attribute.to_s.tr("_", " ").capitalize} #{message}" }
        end
        super(problems.empty? ? nil : problems.join(", "), status: status, body: body)
      end

      def errors = body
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
        Authorization: "Bearer #{api_key}"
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
      http.use_ssl = true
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
    rescue StandardError => e
      logger.info "#{event} trigger failed with error => #{e}"
    end

    # Helpers for the Shipyrd API, in the style of twilio-ruby: create one client
    # with a user's API token and call these on it. Each delegates to the class
    # that knows that part of the API, so nothing has to be built per call.
    #
    #   client = Shipyrd::Client.new(host: "https://api.shipyrd.io", api_key: user_api_token)
    #   client.me
    #   client.lock_destination("production", application: "shipyrd-web")
    #   client.unlock_destination("production", application: "shipyrd-web")

    # Who the API token belongs to. See Shipyrd::User.me.
    def me
      Shipyrd::User.me(client: self)
    end

    def applications(organization_id: nil)
      Shipyrd::Application.all(client: self, organization_id: organization_id)
    end

    def destination(name, application:, organization_id: nil)
      destination_for(name, application, organization_id).get
    end

    def deploys(name, application:, organization_id: nil, page: nil, per_page: nil)
      destination_for(name, application, organization_id).deploys(page: page, per_page: per_page)
    end

    # Locks a destination as the token's user. name nil or "" is the destination
    # with a blank name; application is the slug or id; organization_id is only
    # needed when the slug is in several of the user's organizations. Returns the
    # destination's state, and raises Shipyrd::Destination::LockHeld if someone
    # else holds it. See Shipyrd::Destination#lock.
    def lock_destination(name, application:, organization_id: nil)
      destination_for(name, application, organization_id).lock
    end

    # Unlocks a destination, whoever holds the lock. See Shipyrd::Destination#unlock.
    def unlock_destination(name, application:, organization_id: nil)
      destination_for(name, application, organization_id).unlock
    end

    def create_application(name:, organization_id:, slug: nil, repository_url: nil)
      Shipyrd::Application.create(
        name: name, organization_id: organization_id, slug: slug, repository_url: repository_url, client: self
      )
    end

    def create_destination(name, application:, organization_id: nil, branch: nil, url: nil)
      destination_for(name, application, organization_id).create(branch: branch, url: url)
    end

    # Sends one request to the Shipyrd API as the holder of api_key, always over
    # https, and returns the JSON object it answers with. method is a symbol, such
    # as :get, :post, :put or :delete; path is the path from the host, already
    # escaped; body, when given, is sent as JSON. A failure raises one of the
    # errors above.
    def request(method, path, query: {}, body: nil)
      raise ArgumentError, "an API key is required" unless api_key

      uri = URI("#{host}#{path}")
      uri.query = URI.encode_www_form(query) unless query.empty?

      read(perform(method, uri, body))
    end

    def env
      ENV.slice(*ENV_VARS)
    end

    def performer
      github_username.empty? ? Shipyrd.configuration.performer : "https://github.com/#{github_username}"
    end

    def github_username
      `gh config get -h github.com username`.chomp
    rescue StandardError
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
      return host if host.start_with?("https")

      "https://#{host}"
    end

    private

    def destination_for(name, application, organization_id)
      Shipyrd::Destination.new(application: application, name: name, organization_id: organization_id, client: self)
    end

    def perform(method, uri, body = nil)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 5
      http.write_timeout = 5
      # Net::HTTP quietly retries an idempotent request (PUT and DELETE included)
      # once after a lost response. Replaying an unlock could clear a lock someone
      # took after the first one landed, so a failure goes to the caller instead.
      http.max_retries = 0
      headers = {"Accept" => "application/json", "Authorization" => "Bearer #{api_key}"}
      headers["Content-Type"] = "application/json" if body

      http.send_request(method.to_s.upcase, uri.request_uri, body && JSON.generate(body), headers)
    rescue *NETWORK_ERRORS => e
      raise Unavailable, "Shipyrd could not be reached: #{e.class}"
    end

    def read(response)
      status = response.code.to_i
      body = parse_body(response)

      case status
      when 200..299
        return body if body.is_a?(Hash) || body.is_a?(Array)

        raise UnexpectedResponse.new("Shipyrd responded #{status} without JSON", status: status)
      when 401 then raise Unauthorized.new(status: status, body: body)
      when 404 then raise NotFound.new(status: status, body: body)
      when 409 then raise Conflict.new(status: status, body: body)
      when 422 then raise UnprocessableEntity.new(status: status, body: body)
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
  end
end
