# frozen_string_literal: true

module Shipyrd
  class Application
    def self.all(client: Shipyrd::Client.new, organization_id: nil)
      query = organization_id ? {organization_id: organization_id} : {}
      client.request(:get, "/applications", query: query)
    end

    # POST /applications as JSON, in the organization organization_id names.
    # Returns the new application, with its setup_url but never its deploy
    # token. Anything Shipyrd will not save, such as a taken slug, raises
    # Shipyrd::Client::Invalid.
    def self.create(name:, organization_id:, slug: nil, repository_url: nil, client: Shipyrd::Client.new)
      raise ArgumentError, "organization_id is required" if organization_id.nil?

      application = {name: name, slug: slug, repository_url: repository_url}.compact

      client.request(:post, "/applications", body: {organization_id: organization_id, application: application})
    rescue Shipyrd::Client::UnprocessableEntity => e
      raise Shipyrd::Client::Invalid.new(status: e.status, body: e.body)
    end
  end
end
