# frozen_string_literal: true

require "test_helper"

class TestShipyrdUser < Minitest::Test
  HOST = "https://api.shipyrd.test"

  ME = {
    "user" => {"id" => 1, "name" => "Ada", "email" => "ada@example.com", "display_name" => "ada"},
    "organizations" => [{"id" => 3, "name" => "Acme", "active_subscription" => true, "admin" => true}],
    "billing_url" => "https://app.shipyrd.io/billing/checkout"
  }.freeze

  describe "Shipyrd::User.me" do
    after do
      Shipyrd.reset_configuration!
    end

    it "gets /me as the client's user and returns it" do
      client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
      stub = stub_request(:get, "#{HOST}/me")
        .with(headers: {"Authorization" => "Bearer user-token", "Accept" => "application/json"})
        .to_return(status: 200, body: ME.to_json)

      assert_equal ME, Shipyrd::User.me(client: client)
      assert_requested stub
    end

    it "uses the configured client by default" do
      Shipyrd.configure do |config|
        config.host = HOST
        config.api_key = "configured-token"
      end
      stub = stub_request(:get, "#{HOST}/me").with(headers: {"Authorization" => "Bearer configured-token"}).to_return(status: 200, body: "{}")

      Shipyrd::User.me
      assert_requested stub
    end

    it "an unknown or application token is Unauthorized" do
      client = Shipyrd::Client.new(host: HOST, api_key: "nope")
      stub_request(:get, "#{HOST}/me").to_return(status: 401, body: {"error" => "Invalid token"}.to_json)

      assert_raises(Shipyrd::Client::Unauthorized) { Shipyrd::User.me(client: client) }
    end
  end
end
