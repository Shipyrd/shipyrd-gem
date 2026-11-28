# frozen_string_literal: true

require "test_helper"

# One client, a helper per call, as in twilio-ruby.
class TestShipyrdClientHelpers < Minitest::Test
  HOST = "https://api.shipyrd.test"
  DESTINATION = "#{HOST}/applications/shipyrd-web/destinations/production"

  describe "Shipyrd::Client helpers" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    it "me gets /me" do
      stub = stub_request(:get, "#{HOST}/me").to_return(status: 200, body: {"user" => {"id" => 1}}.to_json)

      assert_equal({"user" => {"id" => 1}}, @client.me)
      assert_requested stub
    end

    it "lock_destination takes the destination name first, then the application" do
      stub = stub_request(:put, "#{DESTINATION}/lock")
        .with(headers: {"Authorization" => "Bearer user-token"})
        .to_return(status: 200, body: {"locked" => true}.to_json)

      assert_equal({"locked" => true}, @client.lock_destination("production", application: "shipyrd-web"))
      assert_requested stub
    end

    it "unlock_destination deletes .../unlock" do
      stub = stub_request(:delete, "#{DESTINATION}/unlock").to_return(status: 200, body: {"locked" => false}.to_json)

      assert_equal({"locked" => false}, @client.unlock_destination("production", application: "shipyrd-web"))
      assert_requested stub
    end

    it "passes organization_id, and nil names the blank destination" do
      stub = stub_request(:put, "#{HOST}/applications/shipyrd-web/destinations/default/lock?organization_id=7")
        .to_return(status: 200, body: "{}")

      @client.lock_destination(nil, application: "shipyrd-web", organization_id: 7)
      assert_requested stub
    end

    it "raises what Shipyrd::Destination raises" do
      stub_request(:put, "#{DESTINATION}/lock").to_return(status: 409, body: {"code" => "lock_held", "locked_by" => "grace"}.to_json)

      error = assert_raises(Shipyrd::Destination::LockHeld) { @client.lock_destination("production", application: "shipyrd-web") }
      assert_equal "grace", error.locked_by
    end
  end
end
