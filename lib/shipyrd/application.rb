# frozen_string_literal: true

module Shipyrd
  class Application
    # The user belongs to more than one organization, so Shipyrd will not guess
    # which one a new application belongs in. Pass organization_id;
    # #organizations lists the candidates.
    class OrganizationRequired < Shipyrd::Client::UnprocessableEntity
      def organizations = body["organizations"]
    end

    # An application Shipyrd will not save, such as one whose slug is taken. The
    # message is Shipyrd's sentence; #errors is by attribute.
    class Invalid < Shipyrd::Client::UnprocessableEntity
      def errors = body["errors"] || {}
    end

    def self.all(client: Shipyrd::Client.new, organization_id: nil)
      query = organization_id ? {organization_id: organization_id} : {}
      client.request(:get, "/applications", query: query)
    end

    # POST /applications as JSON. destinations is a list of {name:, branch:}
    # hashes. Returns the new application, with its setup_url but never its
    # deploy token.
    def self.create(name:, slug: nil, repository_url: nil, organization_id: nil, destinations: [], client: Shipyrd::Client.new)
      application = {name: name, slug: slug, repository_url: repository_url}.compact
      application[:destinations_attributes] = destinations unless destinations.empty?

      body = {application: application}
      body[:organization_id] = organization_id if organization_id

      client.request(:post, "/applications", body: body)
    rescue Shipyrd::Client::UnprocessableEntity => e
      raise OrganizationRequired.new(status: e.status, body: e.body) if e.body.key?("organizations")
      raise Invalid.new(status: e.status, body: e.body) if e.body.key?("errors")

      raise
    end
  end
end
