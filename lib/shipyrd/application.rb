# frozen_string_literal: true

# A Shipyrd application, for listing the ones a user can see.
class Shipyrd::Application
  # GET /applications as JSON: every application in the user's organizations,
  # or in the one organization_id names. Each has its slug, organization, and
  # destination_states with each destination's lock and latest deploy.
  def self.all(client: Shipyrd::Client.new, organization_id: nil)
    query = organization_id ? {organization_id: organization_id} : {}
    client.request(:get, "/applications", query: query)
  end
end
