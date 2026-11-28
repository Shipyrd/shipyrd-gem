# frozen_string_literal: true

# A Shipyrd user, for asking who a user API token belongs to.
#
#   client = Shipyrd::Client.new(host: "https://api.shipyrd.io", api_key: user_api_token)
#   Shipyrd::User.me(client: client)
#   # => {"user" => {"id", "name", "email", "display_name"},
#   #     "organizations" => [{"id", "name", "active_subscription", "admin"}],
#   #     "billing_url" => "https://..."}
#
# Like Shipyrd::Destination, it needs a user's API token, not an application's
# SHIPYRD_API_KEY.
module Shipyrd
  class User
    # GET /me as JSON: the token's user, the organizations they belong to, each
    # with whether it has an active subscription, and where to subscribe. Raises
    # Shipyrd::Client::Unauthorized for an unknown or application token.
    def self.me(client: Shipyrd::Client.new)
      client.request(:get, "/me")
    end
  end
end
