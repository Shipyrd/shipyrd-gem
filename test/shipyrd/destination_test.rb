# frozen_string_literal: true

require "test_helper"

class TestShipyrdDestination < Minitest::Test
  HOST = "https://api.shipyrd.test"
  LOCK_URL = "#{HOST}/applications/shipyrd-web/destinations/production/lock".freeze
  UNLOCK_URL = "#{HOST}/applications/shipyrd-web/destinations/production/unlock".freeze

  STATE = {
    "name" => "production",
    "display_name" => "production",
    "locked" => true,
    "locked_by" => "ada",
    "locked_at" => "2026-11-28T17:00:00Z"
  }.freeze

  describe "Shipyrd::Destination" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    after do
      Shipyrd.reset_configuration!
    end

    def destination(name = "production", **options)
      Shipyrd::Destination.new(application: "shipyrd-web", name: name, client: @client, **options)
    end

    it "locks with a PUT as the client's user and returns the state" do
      stub = stub_request(:put, LOCK_URL)
        .with(headers: {"Authorization" => "Bearer user-token"})
        .to_return(status: 200, body: STATE.to_json)

      assert_equal STATE, destination.lock
      assert_requested stub
    end

    it "unlocks with a DELETE, whoever holds the lock" do
      stub = stub_request(:delete, UNLOCK_URL).to_return(status: 200, body: STATE.merge("locked" => false).to_json)

      assert_equal false, destination.unlock["locked"]
      assert_requested stub
    end

    it "creates with a POST to the application's destinations, sending only what was given" do
      stub = stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations")
        .with(body: {"destination" => {"name" => "production", "url" => "https://example.com"}})
        .to_return(status: 201, body: STATE.to_json)

      assert_equal STATE, destination.create(url: "https://example.com")
      assert_requested stub
    end

    it "creates the default destination by sending no name, however it was named" do
      [nil, "", "default"].each do |name|
        stub = stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations")
          .with(body: {"destination" => {}})
          .to_return(status: 201, body: "{}")

        destination(name).create
        assert_requested stub
        WebMock.reset!
      end
    end

    it "passes organization_id when given, to narrow a slug" do
      stub = stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations?organization_id=7").to_return(status: 201, body: "{}")

      destination(organization_id: 7).create
      assert_requested stub
    end

    it "a name the application already has is Invalid, with its errors in a sentence" do
      stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations").to_return(status: 422, body: {"name" => ["has already been taken"]}.to_json)

      error = assert_raises(Shipyrd::Client::Invalid) { destination.create }
      assert_equal "Name has already been taken", error.message
      assert_equal({"name" => ["has already been taken"]}, error.errors)
    end

    it "an ambiguous slug on create is still AmbiguousApplication" do
      stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations").to_return(status: 422, body: {"organizations" => [{"id" => 3}]}.to_json)

      error = assert_raises(Shipyrd::Destination::AmbiguousApplication) { destination.create }
      refute_kind_of Shipyrd::Client::Invalid, error
    end

    it "an unknown application on create is NotFound" do
      stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations").to_return(status: 404, body: {"error" => "Not found"}.to_json)

      assert_raises(Shipyrd::Destination::NotFound) { destination.create }
    end

    it "calls a blank destination default" do
      [nil, ""].each do |name|
        stub = stub_request(:put, "#{HOST}/applications/shipyrd-web/destinations/default/lock").to_return(status: 200, body: "{}")

        destination(name).lock
        assert_requested stub
        WebMock.reset!
      end
    end

    it "escapes each path segment, dots included, which Rails would read as a format" do
      stub = stub_request(:put, "#{HOST}/applications/shipyrd-web/destinations/eu%2Eproduction%2Fa%20b/lock")
        .to_return(status: 200, body: "{}")

      destination("eu.production/a b").lock
      assert_requested stub
    end

    it "passes organization_id when given" do
      stub = stub_request(:put, "#{LOCK_URL}?organization_id=7").to_return(status: 200, body: "{}")

      destination(organization_id: 7).lock
      assert_requested stub
    end

    it "uses the configured client by default" do
      Shipyrd.configure do |config|
        config.host = HOST
        config.api_key = "configured-token"
      end
      stub = stub_request(:put, LOCK_URL).with(headers: {"Authorization" => "Bearer configured-token"}).to_return(status: 200, body: "{}")

      Shipyrd::Destination.new(application: "shipyrd-web", name: "production").lock
      assert_requested stub
    end

    it "someone else's lock is LockHeld, a Conflict, naming them" do
      stub_request(:put, LOCK_URL).to_return(status: 409, body: {
        "error" => "production is already locked by grace.",
        "locked_by" => "grace", "locked_at" => "2026-11-28T16:00:00Z"
      }.to_json)

      error = assert_raises(Shipyrd::Destination::LockHeld) { destination.lock }
      assert_kind_of Shipyrd::Client::Conflict, error
      assert_equal "grace", error.locked_by
      assert_equal "2026-11-28T16:00:00Z", error.locked_at
      assert_equal "production is already locked by grace.", error.message
    end

    it "a conflict that does not say who holds it stays a Conflict" do
      stub_request(:put, LOCK_URL).to_return(status: 409, body: {"error" => "something else"}.to_json)

      error = assert_raises(Shipyrd::Client::Conflict) { destination.lock }
      refute_kind_of Shipyrd::Destination::LockHeld, error
    end

    it "an ambiguous slug is AmbiguousApplication, listing the organizations" do
      stub_request(:put, LOCK_URL).to_return(status: 422, body: {
        "organizations" => [{"id" => 3, "name" => "Acme"}, {"id" => 7, "name" => "Side project"}]
      }.to_json)

      error = assert_raises(Shipyrd::Destination::AmbiguousApplication) { destination.lock }
      assert_equal([3, 7], error.organizations.map { |organization| organization["id"] })
    end

    it "any other 422 stays an UnprocessableEntity" do
      stub_request(:put, LOCK_URL).to_return(status: 422, body: {"error" => "nope"}.to_json)

      error = assert_raises(Shipyrd::Client::UnprocessableEntity) { destination.lock }
      refute_kind_of Shipyrd::Destination::AmbiguousApplication, error
    end

    it "an unknown destination is NotFound, with the ones that exist" do
      stub_request(:put, LOCK_URL).to_return(status: 404, body: {
        "error" => "Not found", "destinations" => ["staging"]
      }.to_json)

      error = assert_raises(Shipyrd::Destination::NotFound) { destination.lock }
      assert_kind_of Shipyrd::Client::NotFound, error
      assert_equal ["staging"], error.destinations
    end

    it "an unknown application is NotFound without destinations" do
      stub_request(:put, LOCK_URL).to_return(status: 404, body: {"error" => "Not found"}.to_json)

      error = assert_raises(Shipyrd::Destination::NotFound) { destination.lock }
      assert_nil error.destinations
    end

    it "other failures come through as the client raised them" do
      stub_request(:put, LOCK_URL).to_return(status: 503, body: "")

      assert_raises(Shipyrd::Client::Unavailable) { destination.lock }
    end
  end
end
