# frozen_string_literal: true

# A destination of an application in Shipyrd, for changing its lock as a Shipyrd
# user. The client makes the requests; this knows the lock endpoints and what
# their errors mean.
#
#   client = Shipyrd::Client.new(host: "https://api.shipyrd.io", api_key: user_api_token)
#   destination = Shipyrd::Destination.new(application: "shipyrd-web", name: "production", client: client)
#   destination.lock
#   destination.unlock
#
# The client needs a user's API token, not an application's SHIPYRD_API_KEY,
# because a lock is attributed to a person.
module Shipyrd
  class Destination
    # Locking a destination someone else holds. Nothing was changed.
    class LockHeld < Shipyrd::Client::Conflict
      def locked_by = body["locked_by"]

      def locked_at = body["locked_at"]
    end

    # The slug names an application in more than one of the user's organizations.
    # Pass organization_id; #organizations lists the candidates.
    class AmbiguousApplication < Shipyrd::Client::UnprocessableEntity
      def organizations = body["organizations"]
    end

    # No such application, or no such destination on it. #destinations lists the
    # application's destinations when it was the latter, and is nil when the
    # application itself was not found.
    class NotFound < Shipyrd::Client::NotFound
      def destinations = body["destinations"]
    end

    attr_reader :application, :name, :organization_id, :client

    # application is the application's slug (or its id). name is the destination's; nil or ""
    # mean the destination with a blank name. organization_id is only needed when
    # the slug exists in more than one of the user's organizations.
    def initialize(application:, name: nil, organization_id: nil, client: Shipyrd::Client.new)
      @application = application
      @name = name
      @organization_id = organization_id
      @client = client
    end

    def get
      translating_errors { client.request(:get, destination_path, query: query) }
    end

    def deploys(page: nil, per_page: nil)
      translating_errors do
        client.request(:get, "#{destination_path}/deploys", query: query(page: page, per_page: per_page))
      end
    end

    # Locks the destination as the client's user, so nobody else can deploy it.
    # Returns the destination's state as a Hash. Your own lock again is a no-op;
    # someone else's raises LockHeld.
    def lock
      change_lock(:put, "lock")
    end

    # Unlocks the destination, whoever holds the lock. Returns the destination's
    # state as a Hash. Not locked is a no-op.
    def unlock
      change_lock(:delete, "unlock")
    end

    # Creates the destination on the application. The default destination is
    # created by sending no name. Returns its state as a Hash. A name the
    # application already has raises Shipyrd::Client::Invalid.
    def create(branch: nil, url: nil)
      attributes = {name: (path_name unless path_name == "default"), branch: branch, url: url}.compact

      translating_errors do
        client.request(:post, collection_path, query: query, body: {destination: attributes})
      end
    rescue AmbiguousApplication
      raise
    rescue Shipyrd::Client::UnprocessableEntity => e
      raise Shipyrd::Client::Invalid.new(status: e.status, body: e.body)
    end

    private

    def change_lock(method, action)
      translating_errors { client.request(method, "#{destination_path}/#{action}", query: query) }
    end

    def query(**extra)
      base = organization_id ? {organization_id: organization_id} : {}
      base.merge(extra.compact)
    end

    # Told apart by what the body carries: a held lock says who holds it, an
    # ambiguous slug lists the organizations.
    def translating_errors
      yield
    rescue Shipyrd::Client::Conflict => e
      raise LockHeld.new(status: e.status, body: e.body) if e.body.key?("locked_by")

      raise
    rescue Shipyrd::Client::UnprocessableEntity => e
      raise AmbiguousApplication.new(status: e.status, body: e.body) if e.body.key?("organizations")

      raise
    rescue Shipyrd::Client::NotFound => e
      raise NotFound.new(status: e.status, body: e.body)
    end

    def destination_path
      "#{collection_path}/#{escape(path_name)}"
    end

    def collection_path
      "/applications/#{escape(application)}/destinations"
    end

    # The API names the blank destination "default".
    def path_name
      name.nil? || name.to_s.empty? ? "default" : name.to_s
    end

    # Percent-encodes one path segment. Not URI.encode_www_form_component, which
    # writes a space as "+", and that is a literal plus in a path. Dots are encoded
    # too: Rails reads a literal dot in a route's :id as the start of a format, so
    # "eu.production" would not route, and "eu%2Eproduction" does.
    def escape(segment)
      segment.to_s.gsub(/[^a-zA-Z0-9_~-]/) { |char| char.bytes.map { |byte| format("%%%02X", byte) }.join }
    end
  end
end
