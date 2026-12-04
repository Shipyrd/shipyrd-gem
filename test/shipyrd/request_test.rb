# frozen_string_literal: true

require "test_helper"

class TestShipyrdRequest < Minitest::Test
  HOST = "https://api.shipyrd.test"
  URL = "#{HOST}/api/me".freeze

  describe "#request" do
    before do
      @client = Shipyrd::Client.new(host: HOST, api_key: "user-token")
    end

    it "sends the method as a symbol, with the token, and returns the JSON object" do
      stub = stub_request(:put, URL)
        .with(headers: {"Authorization" => "Bearer user-token", "Accept" => "application/json"})
        .to_return(status: 200, body: {"ok" => true}.to_json)

      assert_equal({"ok" => true}, @client.request(:put, "/api/me"))
      assert_requested stub
    end

    it "adds query parameters" do
      stub = stub_request(:get, "#{URL}?organization_id=7").to_return(status: 200, body: "{}")

      @client.request(:get, "/api/me", query: {organization_id: 7})
      assert_requested stub
    end

    it "always uses https, adding it to a bare host" do
      client = Shipyrd::Client.new(host: "api.shipyrd.test", api_key: "user-token")
      stub = stub_request(:get, URL).to_return(status: 200, body: "{}")

      client.request(:get, "/api/me")
      assert_requested stub
    end

    it "refuses to send without an API key" do
      client = Shipyrd::Client.new(host: HOST, api_key: nil)

      assert_raises(ArgumentError) { client.request(:get, "/api/me") }
    end

    it "maps each status to an error carrying the status and body" do
      {
        401 => Shipyrd::Client::Unauthorized,
        402 => Shipyrd::Client::UnexpectedResponse,
        404 => Shipyrd::Client::NotFound,
        409 => Shipyrd::Client::Conflict,
        418 => Shipyrd::Client::UnexpectedResponse,
        422 => Shipyrd::Client::UnprocessableEntity,
        429 => Shipyrd::Client::RateLimited,
        503 => Shipyrd::Client::Unavailable
      }.each do |status, error_class|
        stub_request(:get, URL).to_return(status: status, body: {"error" => "nope", "detail" => "x"}.to_json)

        error = assert_raises(error_class, status.to_s) { @client.request(:get, "/api/me") }
        assert_equal status, error.status
        assert_equal({"error" => "nope", "detail" => "x"}, error.body)
        assert_equal "nope", error.message
        WebMock.reset!
      end
    end

    it "an error without a body still says what happened" do
      stub_request(:get, URL).to_return(status: 503, body: "")

      error = assert_raises(Shipyrd::Client::Unavailable) { @client.request(:get, "/api/me") }
      assert_equal "Shipyrd responded 503", error.message
      assert_equal({}, error.body)
    end

    it "returns a JSON array as well as an object" do
      stub_request(:get, URL).to_return(status: 200, body: [{"id" => 1}].to_json)

      assert_equal [{"id" => 1}], @client.request(:get, "/api/me")
    end

    it "a success that is not JSON is UnexpectedResponse" do
      stub_request(:get, URL).to_return(status: 200, body: "<html></html>")

      assert_raises(Shipyrd::Client::UnexpectedResponse) { @client.request(:get, "/api/me") }
    end

    it "no connection is Unavailable, and the token stays out of the message" do
      stub_request(:get, URL).to_raise(Errno::ECONNREFUSED)

      error = assert_raises(Shipyrd::Client::Unavailable) { @client.request(:get, "/api/me") }
      refute_includes error.message, "user-token"
    end

    # WebMock intercepts above Net::HTTP's own retry, so assert the setting.
    it "turns off Net::HTTP's silent retry of idempotent requests" do
      Net::HTTP.any_instance.expects(:max_retries=).with(0)
      stub_request(:put, URL).to_return(status: 200, body: "{}")

      @client.request(:put, "/api/me")
    end

    it "sends a body as JSON, saying so" do
      stub = stub_request(:post, URL)
        .with(body: {"application" => {"name" => "Billing"}}, headers: {"Content-Type" => "application/json"})
        .to_return(status: 201, body: "{}")

      @client.request(:post, "/api/me", body: {application: {name: "Billing"}})
      assert_requested stub
    end

    it "sends no body or content type without one" do
      stub = stub_request(:get, URL).with { |request| request.body.to_s.empty? && !request.headers.key?("Content-Type") }
        .to_return(status: 200, body: "{}")

      @client.request(:get, "/api/me")
      assert_requested stub
    end

    it "a timeout is Unavailable" do
      stub_request(:get, URL).to_timeout

      assert_raises(Shipyrd::Client::Unavailable) { @client.request(:get, "/api/me") }
    end
  end
end
