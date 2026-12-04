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
      Shipyrd::Application.create(name: "Billing", client: @client, **options)
    end

    it "posts only what was given and returns the new application" do
      stub = stub_request(:post, URL)
        .with(body: {"application" => {"name" => "Billing", "repository_url" => "https://github.com/acme/billing"}},
          headers: {"Authorization" => "Bearer user-token", "Content-Type" => "application/json"})
        .to_return(status: 201, body: {"slug" => "billing"}.to_json)

      assert_equal({"slug" => "billing"}, create(repository_url: "https://github.com/acme/billing"))
      assert_requested stub
    end

    it "a user in several organizations is OrganizationRequired, listing them" do
      stub_request(:post, URL).to_return(status: 422, body: {
        "error" => "You belong to more than one organization. Pass organization_id.",
        "organizations" => [{"id" => 3, "name" => "Acme"}, {"id" => 7, "name" => "Side project"}]
      }.to_json)

      error = assert_raises(Shipyrd::Application::OrganizationRequired) { create }
      assert_equal([3, 7], error.organizations.map { |organization| organization["id"] })
    end

    it "an application Shipyrd will not save is Invalid, with its sentence and errors" do
      stub_request(:post, URL).to_return(status: 422, body: {
        "error" => "Slug has already been taken", "errors" => {"slug" => ["has already been taken"]}
      }.to_json)

      error = assert_raises(Shipyrd::Application::Invalid) { create(slug: "billing") }
      assert_equal "Slug has already been taken", error.message
      assert_equal({"slug" => ["has already been taken"]}, error.errors)
    end

    it "any other 422 stays an UnprocessableEntity" do
      stub_request(:post, URL).to_return(status: 422, body: {"error" => "nope"}.to_json)

      error = assert_raises(Shipyrd::Client::UnprocessableEntity) { create }
      refute_kind_of Shipyrd::Application::Invalid, error
    end

    it "other failures come through as the client raised them" do
      stub_request(:post, URL).to_return(status: 503, body: "")

      assert_raises(Shipyrd::Client::Unavailable) { create }
    end
  end
end
