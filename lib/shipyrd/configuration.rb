# frozen_string_literal: true

module Shipyrd
  class Configuration
    attr_writer :host, :api_key, :commit_message,
      :recorded_at, :performer, :version, :service_version,
      :hosts, :command, :subcommand, :role, :destination, :runtime

    def host
      @host || ENV.fetch("SHIPYRD_HOST", nil)
    end

    def api_key
      @api_key || ENV.fetch("SHIPYRD_API_KEY", nil)
    end

    def commit_message
      @commit_message || ENV.fetch("SHIPYRD_COMMIT_MESSAGE", nil)
    end

    def recorded_at
      @recorded_at || ENV["SHIPYRD_RECORDED_AT"] || ENV.fetch("KAMAL_RECORDED_AT", nil)
    end

    def performer
      @performer || ENV["SHIPYRD_PERFORMER"] || ENV.fetch("KAMAL_PERFORMER", nil)
    end

    def version
      @version || ENV["SHIPYRD_VERSION"] || ENV.fetch("KAMAL_VERSION", nil)
    end

    def service_version
      @service_version || ENV["SHIPYRD_SERVICE_VERSION"] || ENV.fetch("KAMAL_SERVICE_VERSION", nil)
    end

    def hosts
      @hosts || ENV["SHIPYRD_HOSTS"] || ENV.fetch("KAMAL_HOSTS", nil)
    end

    def command
      @command || ENV["SHIPYRD_COMMAND"] || ENV.fetch("KAMAL_COMMAND", nil)
    end

    def subcommand
      @subcommand || ENV["SHIPYRD_SUBCOMMAND"] || ENV.fetch("KAMAL_SUBCOMMAND", nil)
    end

    def role
      @role || ENV["SHIPYRD_ROLE"] || ENV.fetch("KAMAL_ROLE", nil)
    end

    def destination
      @destination || ENV["SHIPYRD_DESTINATION"] || ENV.fetch("KAMAL_DESTINATION", nil)
    end

    def runtime
      @runtime || ENV["SHIPYRD_RUNTIME"] || ENV.fetch("KAMAL_RUNTIME", nil)
    end
  end
end
