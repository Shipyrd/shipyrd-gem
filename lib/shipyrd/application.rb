# frozen_string_literal: true

module Shipyrd
  class Application
    def self.all(client: Shipyrd::Client.new, organization_id: nil)
      query = organization_id ? {organization_id: organization_id} : {}
      client.request(:get, "/applications", query: query)
    end
  end
end
