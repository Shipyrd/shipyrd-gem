# frozen_string_literal: true

require "test_helper"

class TestShipyrdLock < Minitest::Test
  HOST = "https://api.shipyrd.test"
  LOCK_URL = "#{HOST}/api/applications/shipyrd-web/destinations/production/lock"

  STATE = {
    "name" => "production",
    "display_name" => "production",
    "locked" => true,
    "locked_by" => "ada",
    "locked_at" => "2026-11-28T17:00:00Z"
  }.freeze

  describe "#lock and #unlock" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    after do
      Shipyrd.reset_configuration!
    end

    it "locks with a PUT as the token's user and returns the destination" do
      stub = stub_request(:put, LOCK_URL)
        .with(headers: {"Authorization" => "Bearer user-token", "Accept" => "application/json"})
        .to_return(status: 200, body: STATE.to_json, headers: {"Content-Type" => "application/json"})

      assert_equal STATE, @client.lock(application: "shipyrd-web", destination: "production")
      assert_requested stub
    end

    it "unlocks with a DELETE" do
      stub = stub_request(:delete, LOCK_URL)
        .to_return(status: 200, body: STATE.merge("locked" => false).to_json)

      assert_equal false, @client.unlock(application: "shipyrd-web", destination: "production")["locked"]
      assert_requested stub
    end

    it "calls a blank destination default" do
      [nil, ""].each do |destination|
        stub = stub_request(:put, "#{HOST}/api/applications/shipyrd-web/destinations/default/lock")
          .to_return(status: 200, body: "{}")

        @client.lock(application: "shipyrd-web", destination: destination)
        assert_requested stub
        WebMock.reset!
      end
    end

    it "escapes each path segment, keeping dots" do
      stub = stub_request(:put, "#{HOST}/api/applications/shipyrd-web/destinations/eu.production%2Fa%20b/lock")
        .to_return(status: 200, body: "{}")

      @client.lock(application: "shipyrd-web", destination: "eu.production/a b")
      assert_requested stub
    end

    it "passes organization_id when given" do
      stub = stub_request(:put, "#{LOCK_URL}?organization_id=7").to_return(status: 200, body: "{}")

      @client.lock(application: "shipyrd-web", destination: "production", organization_id: 7)
      assert_requested stub
    end

    it "talks plain http to an http host, for local development" do
      client = Shipyrd::Client.new(host: "http://localhost:3000", api_key: "user-token")
      stub = stub_request(:put, "http://localhost:3000/api/applications/shipyrd-web/destinations/production/lock")
        .to_return(status: 200, body: "{}")

      client.lock(application: "shipyrd-web", destination: "production")
      assert_requested stub
    end

    it "refuses to send without an API key" do
      client = Shipyrd::Client.new(host: HOST, api_key: nil)

      assert_raises(ArgumentError) { client.lock(application: "shipyrd-web", destination: "production") }
    end

    it "someone else's lock is LockHeld, naming them" do
      stub_request(:put, LOCK_URL).to_return(status: 409, body: {
        "error" => "production is already locked by grace.", "code" => "lock_held",
        "locked_by" => "grace", "locked_at" => "2026-11-28T16:00:00Z"
      }.to_json)

      error = assert_raises(Shipyrd::Client::LockHeld) { @client.lock(application: "shipyrd-web", destination: "production") }
      assert_equal "grace", error.locked_by
      assert_equal "2026-11-28T16:00:00Z", error.locked_at
      assert_equal "production is already locked by grace.", error.message
      assert_equal 409, error.status
    end

    it "an ambiguous slug lists the organizations" do
      stub_request(:put, LOCK_URL).to_return(status: 422, body: {
        "code" => "ambiguous_application", "error" => "Pass organization_id.",
        "organizations" => [{"id" => 3, "name" => "Acme"}, {"id" => 7, "name" => "Side project"}]
      }.to_json)

      error = assert_raises(Shipyrd::Client::AmbiguousApplication) { @client.lock(application: "shipyrd-web", destination: "production") }
      assert_equal [3, 7], error.organizations.map { |organization| organization["id"] }
    end

    it "an unknown destination is NotFound, with the destinations that exist" do
      stub_request(:put, LOCK_URL).to_return(status: 404, body: {
        "code" => "destination_not_found", "error" => "No such destination.", "destinations" => ["staging"]
      }.to_json)

      error = assert_raises(Shipyrd::Client::NotFound) { @client.lock(application: "shipyrd-web", destination: "production") }
      assert_equal "destination_not_found", error.code
      assert_equal ["staging"], error.destinations
    end

    it "no subscription carries the billing URL" do
      stub_request(:put, LOCK_URL).to_return(status: 402, body: {"billing_url" => "https://app.shipyrd.io/billing/checkout"}.to_json)

      error = assert_raises(Shipyrd::Client::SubscriptionRequired) { @client.lock(application: "shipyrd-web", destination: "production") }
      assert_equal "https://app.shipyrd.io/billing/checkout", error.billing_url
    end

    it "maps the remaining statuses" do
      {
        401 => Shipyrd::Client::Unauthorized,
        429 => Shipyrd::Client::RateLimited,
        503 => Shipyrd::Client::Unavailable,
        418 => Shipyrd::Client::UnexpectedResponse
      }.each do |status, error_class|
        stub_request(:put, LOCK_URL).to_return(status: status, body: "")

        assert_raises(error_class, status.to_s) { @client.lock(application: "shipyrd-web", destination: "production") }
        WebMock.reset!
      end
    end

    it "a 422 that is not an ambiguous slug is UnexpectedResponse" do
      stub_request(:put, LOCK_URL).to_return(status: 422, body: {"error" => "nope"}.to_json)

      assert_raises(Shipyrd::Client::UnexpectedResponse) { @client.lock(application: "shipyrd-web", destination: "production") }
    end

    it "a success that is not a JSON object is UnexpectedResponse" do
      stub_request(:put, LOCK_URL).to_return(status: 200, body: "<html></html>")

      assert_raises(Shipyrd::Client::UnexpectedResponse) { @client.lock(application: "shipyrd-web", destination: "production") }
    end

    it "no connection is Unavailable, and the token stays out of the message" do
      stub_request(:put, LOCK_URL).to_raise(Errno::ECONNREFUSED)

      error = assert_raises(Shipyrd::Client::Unavailable) { @client.lock(application: "shipyrd-web", destination: "production") }
      refute_includes error.message, "user-token"
    end

    it "a timeout is Unavailable" do
      stub_request(:put, LOCK_URL).to_timeout

      assert_raises(Shipyrd::Client::Unavailable) { @client.lock(application: "shipyrd-web", destination: "production") }
    end

    it "every error is a Shipyrd::Client::Error, so one rescue catches them" do
      stub_request(:put, LOCK_URL).to_return(status: 409, body: "{}")

      assert_raises(Shipyrd::Client::Error) { @client.lock(application: "shipyrd-web", destination: "production") }
    end
  end
end
