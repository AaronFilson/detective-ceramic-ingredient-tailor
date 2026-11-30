# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries CSIRO / TERN's public Soil and Landscape Grid of Australia (SLGA)
  # SoilDataFederator REST API (`https://esoil.io`) for continental 90m vis-NIR
  # spectroscopic clay-mineralogy predictions (% Kaolinite, % Illite, % Smectite;
  # Viscarra Rossel, 2011, CC-BY 4.0), caching results in `Rails.cache`.
  class CsiroSlgaClient
    class Error < StandardError; end

    BASE_URL = "https://esoil.io"
    ENDPOINT_PATH = "/TERNLandscapes/RasterProductsAPI/Drill"
    CACHE_TTL = 7.days
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 8

    # Cloud-Optimized GeoTIFF paths on TERN SLGA for 90 m Australian spectroscopic clay mineralogy
    ATTRIBUTES = {
      kaolinite: "/datasets/SLGA/NationalMaps/ClayMineralogy/Kaolinite/Kaolinite_30_60_EV_N_P_AU_TRN_N_20210902.tif",
      illite: "/datasets/SLGA/NationalMaps/ClayMineralogy/Illite/Illite_30_60_EV_N_P_AU_TRN_N_20210902.tif",
      smectite: "/datasets/SLGA/NationalMaps/ClayMineralogy/Smectite/Smectite_30_60_EV_N_P_AU_TRN_N_20210902.tif"
    }.freeze

    def self.australian_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      lat.to_f.between?(-44.5, -10.0) && lng.to_f.between?(112.0, 154.0)
    end

    def self.cache_key(lat, lng)
      format("csiro_slga:clay_min:v1:%.3f:%.3f", lat.to_f, lng.to_f)
    end

    def self.cached_lookup(lat:, lng:)
      return nil unless australian_coordinates?(lat, lng)

      Rails.cache.read(cache_key(lat, lng))
    end

    def self.lookup(lat:, lng:, force_refresh: false, **options)
      new(**options).lookup(lat: lat, lng: lng, force_refresh: force_refresh)
    end

    def initialize(
      connection: nil,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      timeout: DEFAULT_TIMEOUT,
      logger: Rails.logger
    )
      @connection = connection
      @open_timeout = open_timeout
      @timeout = timeout
      @logger = logger
    end

    def lookup(lat:, lng:, force_refresh: false)
      lat_f = Float(lat)
      lng_f = Float(lng)
      return nil unless self.class.australian_coordinates?(lat_f, lng_f)

      key = self.class.cache_key(lat_f, lng_f)
      if !force_refresh && (cached = Rails.cache.read(key))
        return cached
      end

      values = {}
      ATTRIBUTES.each do |mineral_sym, property_code|
        pct = fetch_property_pct(lat_f, lng_f, property_code)
        values[mineral_sym.to_s] = pct.round(1) if !pct.nil? && pct >= 0.0
      end
      return nil unless ATTRIBUTES.keys.all? { |k| values.key?(k.to_s) }

      clay_sum = values.values.sum(&:to_f)
      return nil unless clay_sum.between?(40.0, 125.0)

      payload = values.merge(
        "source" => "csiro_slga",
        "citation" => "Viscarra Rossel (2011) / CSIRO Soil & Landscape Grid of Australia (CC-BY 4.0)"
      )
      Rails.cache.write(key, payload, expires_in: CACHE_TTL)
      payload
    rescue StandardError => e
      @logger&.warn("[Clients::CsiroSlgaClient] lookup failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      nil
    end

    private

    def connection
      @connection ||= Faraday.new(url: BASE_URL) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Accept"] = "application/json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def fetch_property_pct(lat, lng, cog_path)
      resp = connection.get(
        ENDPOINT_PATH,
        {
          latitude: lat.round(5),
          longitude: lng.round(5),
          COGPath: cog_path,
          verbose: "false",
          format: "json"
        }
      )
      return nil unless resp.status >= 200 && resp.status < 300

      parsed = JSON.parse(resp.body.to_s)
      extract_numeric_value(parsed)
    rescue StandardError
      nil
    end

    def extract_numeric_value(obj)
      case obj
      when Numeric
        obj.to_f.clamp(0.0, 100.0)
      when Hash
        %w[value mean val estimate pct Value Mean].each do |k|
          return Float(obj[k]).clamp(0.0, 100.0) if obj[k].is_a?(Numeric) || obj[k].to_s.match?(/\A\d+(?:\.\d+)?\z/)
        end
        %w[data result results layers values Data Result Layers Values].each do |nested_key|
          next unless obj.key?(nested_key)

          found = extract_numeric_value(obj[nested_key])
          return found unless found.nil?
        end
        nil
      when Array
        vals = obj.filter_map { |item| extract_numeric_value(item) }
        vals.any? ? (vals.sum / vals.size.to_f) : nil
      end
    end
  end
end
