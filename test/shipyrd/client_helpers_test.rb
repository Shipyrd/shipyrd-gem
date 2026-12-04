# frozen_string_literal: true

require "test_helper"

# One client, a helper per call, as in twilio-ruby.
class TestShipyrdClientHelpers < Minitest::Test
  HOST = "https://api.shipyrd.test"
  DESTINATION = "#{HOST}/applications/shipyrd-web/destinations/production".freeze

  describe "Shipyrd::Client helpers" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    it "me gets /me" do
      stub = stub_request(:get, "#{HOST}/me").to_return(status: 200, body: {"user" => {"id" => 1}}.to_json)

      assert_equal({"user" => {"id" => 1}}, @client.me)
      assert_requested stub
    end

    it "applications gets /applications and returns the list" do
      list = [{"slug" => "shipyrd-web", "organization" => {"id" => 3, "name" => "Acme"}, "destination_states" => []}]
      stub = stub_request(:get, "#{HOST}/applications")
        .with(headers: {"Authorization" => "Bearer user-token", "Accept" => "application/json"})
        .to_return(status: 200, body: list.to_json)

      assert_equal list, @client.applications
      assert_requested stub
    end

    it "applications narrows to one organization" do
      stub = stub_request(:get, "#{HOST}/applications?organization_id=7").to_return(status: 200, body: "[]")

      assert_equal [], @client.applications(organization_id: 7)
      assert_requested stub
    end

    it "destination gets one destination's state" do
      state = {"name" => "production", "locked" => false, "on_deck_url" => "https://github.com/acme/web/compare/abc...main"}
      stub = stub_request(:get, DESTINATION).to_return(status: 200, body: state.to_json)

      assert_equal state, @client.destination("production", application: "shipyrd-web")
      assert_requested stub
    end

    it "destination passes organization_id, and nil names the blank destination" do
      stub = stub_request(:get, "#{HOST}/applications/shipyrd-web/destinations/default?organization_id=7")
        .to_return(status: 200, body: "{}")

      @client.destination(nil, application: "shipyrd-web", organization_id: 7)
      assert_requested stub
    end

    it "deploys gets a page of a destination's deploy history" do
      page = [{"id" => 28, "version" => "abc1234", "status" => "post-deploy"}]
      stub = stub_request(:get, "#{DESTINATION}/deploys")
        .with(headers: {"Authorization" => "Bearer user-token", "Accept" => "application/json"})
        .to_return(status: 200, body: page.to_json)

      assert_equal page, @client.deploys("production", application: "shipyrd-web")
      assert_requested stub
    end

    it "deploys pages with page and per_page" do
      stub = stub_request(:get, "#{DESTINATION}/deploys?page=2&per_page=50").to_return(status: 200, body: "[]")

      @client.deploys("production", application: "shipyrd-web", page: 2, per_page: 50)
      assert_requested stub
    end

    it "deploys omits the parameters it was not given" do
      stub = stub_request(:get, "#{DESTINATION}/deploys").to_return(status: 200, body: "[]")

      @client.deploys("production", application: "shipyrd-web")
      assert_requested stub
    end

    it "deploys passes organization_id, and nil names the blank destination" do
      stub = stub_request(:get, "#{HOST}/applications/shipyrd-web/destinations/default/deploys?organization_id=7&per_page=2")
        .to_return(status: 200, body: "[]")

      @client.deploys(nil, application: "shipyrd-web", organization_id: 7, per_page: 2)
      assert_requested stub
    end

    it "deploys translates an unknown destination and an ambiguous slug" do
      stub_request(:get, "#{DESTINATION}/deploys")
        .to_return(status: 404, body: {"error" => "Not found", "destinations" => ["staging"]}.to_json)

      error = assert_raises(Shipyrd::Destination::NotFound) { @client.deploys("production", application: "shipyrd-web") }
      assert_equal ["staging"], error.destinations

      stub_request(:get, "#{DESTINATION}/deploys")
        .to_return(status: 422, body: {"organizations" => [{"id" => 3}]}.to_json)

      assert_raises(Shipyrd::Destination::AmbiguousApplication) { @client.deploys("production", application: "shipyrd-web") }
    end

    it "an unknown destination raises Destination::NotFound with the real ones" do
      stub_request(:get, DESTINATION).to_return(status: 404, body: {"error" => "Not found", "destinations" => ["staging"]}.to_json)

      error = assert_raises(Shipyrd::Destination::NotFound) { @client.destination("production", application: "shipyrd-web") }
      assert_equal ["staging"], error.destinations
    end

    it "an ambiguous slug raises Destination::AmbiguousApplication" do
      stub_request(:get, DESTINATION).to_return(status: 422, body: {"organizations" => [{"id" => 3}]}.to_json)

      assert_raises(Shipyrd::Destination::AmbiguousApplication) { @client.destination("production", application: "shipyrd-web") }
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
      stub_request(:put, "#{DESTINATION}/lock").to_return(status: 409, body: {"locked_by" => "grace"}.to_json)

      error = assert_raises(Shipyrd::Destination::LockHeld) { @client.lock_destination("production", application: "shipyrd-web") }
      assert_equal "grace", error.locked_by
    end

    it "create_application posts the application to its organization" do
      created = {"slug" => "billing", "setup_url" => "https://app.shipyrd.test/applications/9/setup?organization_id=7"}
      stub = stub_request(:post, "#{HOST}/applications")
        .with(body: {"organization_id" => 7, "application" => {"name" => "Billing", "slug" => "billing"}})
        .to_return(status: 201, body: created.to_json)

      result = @client.create_application(name: "Billing", organization_id: 7, slug: "billing")

      assert_equal created, result
      assert_requested stub
    end

    it "create_destination posts to the application's destinations" do
      stub = stub_request(:post, "#{HOST}/applications/shipyrd-web/destinations")
        .with(body: {"destination" => {"name" => "staging", "branch" => "develop"}})
        .to_return(status: 201, body: {"name" => "staging"}.to_json)

      assert_equal({"name" => "staging"}, @client.create_destination("staging", application: "shipyrd-web", branch: "develop"))
      assert_requested stub
    end
  end
end
