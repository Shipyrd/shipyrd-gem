# frozen_string_literal: true

require "test_helper"

class TestShipyrdApplication < Minitest::Test
  HOST = "https://api.shipyrd.test"
  URL = "#{HOST}/applications".freeze

  describe "Shipyrd::Application.create" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    def create(**options)
      Shipyrd::Application.create(name: "Billing", organization_id: 7, client: @client, **options)
    end

    it "posts the application to its organization, only what was given, and returns it" do
      stub = stub_request(:post, URL)
        .with(body: {"organization_id" => 7, "application" => {"name" => "Billing", "repository_url" => "https://github.com/acme/billing"}},
          headers: {"Authorization" => "Bearer user-token", "Content-Type" => "application/json"})
        .to_return(status: 201, body: {"slug" => "billing"}.to_json)

      assert_equal({"slug" => "billing"}, create(repository_url: "https://github.com/acme/billing"))
      assert_requested stub
    end

    it "requires organization_id" do
      assert_raises(ArgumentError) { Shipyrd::Application.create(name: "Billing", client: @client) }
    end

    it "refuses a nil organization_id before sending anything" do
      error = assert_raises(ArgumentError) { create(organization_id: nil) }

      assert_equal "organization_id is required", error.message
      assert_not_requested :post, URL
    end

    it "an application Shipyrd will not save is Invalid, with its errors in a sentence" do
      stub_request(:post, URL).to_return(status: 422, body: {
        "slug" => ["has already been taken"], "repository_url" => ["is invalid"]
      }.to_json)

      error = assert_raises(Shipyrd::Client::Invalid) { create(slug: "billing") }
      assert_kind_of Shipyrd::Client::UnprocessableEntity, error
      assert_equal "Slug has already been taken, Repository url is invalid", error.message
      assert_equal({"slug" => ["has already been taken"], "repository_url" => ["is invalid"]}, error.errors)
    end

    it "errors on the application as a whole, or a plain error, are not prefixed with an attribute" do
      stub_request(:post, URL).to_return(status: 422, body: {"base" => ["Organization has reached its application limit"]}.to_json)

      assert_equal "Organization has reached its application limit", assert_raises(Shipyrd::Client::Invalid) { create }.message

      stub_request(:post, URL).to_return(status: 422, body: {"error" => "Something went wrong"}.to_json)

      assert_equal "Something went wrong", assert_raises(Shipyrd::Client::Invalid) { create }.message
    end

    it "a 422 without errors still says what happened" do
      stub_request(:post, URL).to_return(status: 422, body: "")

      error = assert_raises(Shipyrd::Client::Invalid) { create }
      assert_equal "Shipyrd responded 422", error.message
      assert_equal({}, error.errors)
    end

    it "an organization the user is not in is NotFound" do
      stub_request(:post, URL).to_return(status: 404, body: {"error" => "Not found"}.to_json)

      assert_raises(Shipyrd::Client::NotFound) { create }
    end

    it "other failures come through as the client raised them" do
      stub_request(:post, URL).to_return(status: 503, body: "")

      assert_raises(Shipyrd::Client::Unavailable) { create }
    end
  end
end
