require "net/http"
require "uri"
require "json"
require "securerandom"

module Shade
  # Thin HTTP client for the shady.run REST API.
  #
  # Docs: https://shady.run/docs  (OpenAPI: https://shady.run/openapi.json)
  # Auth: Bearer API key (sk_live_...). Input: a GPX file with per-point <time>
  # tags, uploaded as multipart/form-data under the field name "file".
  class Client
    class Error < StandardError; end
    class AuthError < Error; end             # 401 — missing/invalid key
    class EmailUnverifiedError < Error; end  # 403 — account email not verified
    class PayloadTooLargeError < Error; end  # 413 — file > 5 MB or route > 200 km
    class UnprocessableError < Error; end    # 422 — no <time> tags to classify
    class RateLimitedError < Error; end      # 429 — over quota (transient)
    class ServerError < Error; end           # 5xx (transient)
    class TimeoutError < Error; end          # request timed out (transient)

    def initialize(api_key:, base_url: "https://shady.run", timeout: 45)
      @api_key = api_key
      @base_url = base_url.to_s
      @timeout = timeout
    end

    # POST /api/v1/render — labels + map-ready route_geojson + elevation profile.
    def render(gpx_data, filename: "activity.gpx")
      post_multipart("/api/v1/render", gpx_data, filename)
    end

    # POST /api/v1/classify — shade labels + summary only (lighter, higher quota).
    def classify(gpx_data, filename: "activity.gpx")
      post_multipart("/api/v1/classify", gpx_data, filename)
    end

    private

    def post_multipart(path, gpx_data, filename)
      uri = URI.join("#{@base_url}/", path.sub(%r{\A/}, ""))
      boundary = "----ShadeClient#{SecureRandom.hex(12)}"

      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{@api_key}"
      request["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
      request["Accept"] = "application/json"
      request.body = multipart_body(boundary, gpx_data, filename)

      handle(http(uri).request(request))
    rescue Net::OpenTimeout, Net::ReadTimeout => e
      raise TimeoutError, "shade request timed out: #{e.message}"
    end

    def multipart_body(boundary, gpx_data, filename)
      [
        "--#{boundary}",
        %(Content-Disposition: form-data; name="file"; filename="#{filename}"),
        "Content-Type: application/gpx+xml",
        "",
        gpx_data,
        "--#{boundary}--",
        ""
      ].join("\r\n")
    end

    def http(uri)
      Net::HTTP.new(uri.host, uri.port).tap do |h|
        h.use_ssl = uri.scheme == "https"
        h.open_timeout = @timeout
        h.read_timeout = @timeout
      end
    end

    def handle(response)
      case response.code.to_i
      when 200, 201 then parse_json(response.body)
      when 401 then raise AuthError, detail(response)
      when 403 then raise EmailUnverifiedError, detail(response)
      when 413 then raise PayloadTooLargeError, detail(response)
      when 422 then raise UnprocessableError, detail(response)
      when 429 then raise RateLimitedError, detail(response)
      else raise ServerError, "shade API error #{response.code}: #{detail(response)}"
      end
    end

    def parse_json(body)
      JSON.parse(body.to_s)
    rescue JSON::ParserError => e
      raise Error, "invalid JSON from shade API: #{e.message}"
    end

    def detail(response)
      raw =
        begin
          parse_json(response.body).fetch("detail", response.body.to_s)
        rescue Error
          response.body.to_s
        end
      # Cap and sanitize untrusted upstream text before it lands in logs / a column.
      raw.to_s.gsub(/[[:cntrl:]]/, " ").strip[0, 500]
    end
  end
end
