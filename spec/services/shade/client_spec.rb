require "rails_helper"

RSpec.describe Shade::Client do
  subject(:client) { described_class.new(api_key: "sk_live_test", base_url: "https://shady.run") }

  let(:render_url) { "https://shady.run/api/v1/render" }

  it "POSTs multipart GPX with bearer auth and returns parsed JSON" do
    stub_request(:post, render_url).to_return(
      status: 200,
      body: { "summary" => { "point_count" => 3 } }.to_json,
      headers: { "Content-Type" => "application/json" }
    )

    result = client.render("<gpx>hello</gpx>", filename: "run.gpx")

    expect(result.dig("summary", "point_count")).to eq(3)
    expect(WebMock).to(
      have_requested(:post, render_url)
        .with(headers: { "Authorization" => "Bearer sk_live_test" }) do |req|
          req.headers["Content-Type"].to_s.start_with?("multipart/form-data") &&
            req.body.include?("<gpx>hello</gpx>") &&
            req.body.include?('filename="run.gpx"')
        end
    )
  end

  it "raises AuthError on 401" do
    stub_request(:post, render_url).to_return(status: 401, body: { detail: "Missing API key" }.to_json)
    expect { client.render("x") }.to raise_error(described_class::AuthError, /Missing API key/)
  end

  it "raises EmailUnverifiedError on 403" do
    stub_request(:post, render_url).to_return(status: 403, body: { detail: "verify email" }.to_json)
    expect { client.render("x") }.to raise_error(described_class::EmailUnverifiedError)
  end

  it "raises PayloadTooLargeError on 413" do
    stub_request(:post, render_url).to_return(status: 413, body: "too big")
    expect { client.render("x") }.to raise_error(described_class::PayloadTooLargeError)
  end

  it "raises UnprocessableError on 422" do
    stub_request(:post, render_url).to_return(status: 422, body: { detail: "no timestamps" }.to_json)
    expect { client.render("x") }.to raise_error(described_class::UnprocessableError)
  end

  it "raises ServerError on 500" do
    stub_request(:post, render_url).to_return(status: 500, body: "boom")
    expect { client.render("x") }.to raise_error(described_class::ServerError)
  end

  it "raises TimeoutError on a request timeout" do
    stub_request(:post, render_url).to_timeout
    expect { client.render("x") }.to raise_error(described_class::TimeoutError, /timed out/)
  end
end
