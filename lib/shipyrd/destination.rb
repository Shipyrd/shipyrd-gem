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
class Shipyrd::Destination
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

  # No such application, or no such destination on it. #code says which
  # ("application_not_found" or "destination_not_found"); #destinations lists the
  # application's destinations when it was the latter.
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

  private

  def change_lock(method, action)
    query = organization_id ? {organization_id: organization_id} : {}
    client.request(method, "#{destination_path}/#{action}", query: query)
  rescue Shipyrd::Client::Conflict => e
    raise LockHeld.new(status: e.status, body: e.body) if e.code == "lock_held"

    raise
  rescue Shipyrd::Client::UnprocessableEntity => e
    raise AmbiguousApplication.new(status: e.status, body: e.body) if e.code == "ambiguous_application"

    raise
  rescue Shipyrd::Client::NotFound => e
    raise NotFound.new(status: e.status, body: e.body)
  end

  def destination_path
    "/applications/#{escape(application)}/destinations/#{escape(path_name)}"
  end

  # The API names the blank destination "default".
  def path_name
    (name.nil? || name.to_s.empty?) ? "default" : name.to_s
  end

  # Percent-encodes one path segment. Not URI.encode_www_form_component, which
  # writes a space as "+", and that is a literal plus in a path. Dots are encoded
  # too: Rails reads a literal dot in a route's :id as the start of a format, so
  # "eu.production" would not route, and "eu%2Eproduction" does.
  def escape(segment)
    segment.to_s.gsub(/[^a-zA-Z0-9_~-]/) { |char| char.bytes.map { |byte| format("%%%02X", byte) }.join }
  end
end
