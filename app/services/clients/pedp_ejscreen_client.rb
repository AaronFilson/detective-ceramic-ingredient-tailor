# frozen_string_literal: true

require "faraday"
require "json"

module Clients
  # Queries the community-maintained Public Environmental Data Partners (PEDP)
  # EJAM / EJScreen Archive API (`https://api.ejanalysis.com/data`), which preserves
  # block-group environmental burden indicators (pre-1960 housing lead-paint risk,
  # Superfund proximity, hazardous waste TSDF, RMP, UST, NPDES, and traffic proximity)
  # after the official US EPA EJScreen portal was taken offline in Feb 2025.
  class PedpEjscreenClient
    Result = Struct.new(
      :status,
      :buffer_miles,
      :source_name,
      :portal_url,
      :report_url,
      :indicators,
      :elevated_count,
      :message,
      keyword_init: true
    )

    BASE_URL = "https://api.ejanalysis.com"
    DATA_PATH = "/data"
    PORTAL_URL = "https://screening-tools.com/epa-ejscreen"
    SOURCE_NAME = "PEDP EJAM / EJScreen Archive (Community Mirror)"
    DEFAULT_BUFFER_MI = 1.0
    DEFAULT_OPEN_TIMEOUT = 4
    DEFAULT_TIMEOUT = 10
    CACHE_TTL = 24.hours

    INDICATOR_SPECS = [
      {
        key: "lead_paint",
        label: "Pre-1960 Housing (Lead Paint Risk)",
        ceramic_relevance: "High indicator for legacy exterior lead-paint flaking into yard/garden clay.",
        value_keys: %w[pctpre1960 PRE1960PCT lead_paint],
        percentile_keys: %w[pctile.pctpre1960 P_LDPNT P_PRE1960PCT],
        threshold: 75,
        percent_value: true
      },
      {
        key: "superfund",
        label: "Superfund (NPL) Proximity",
        ceramic_relevance: "Proximity-weighted score to National Priorities List hazardous waste sites.",
        value_keys: %w[proximity.npl PNPL npl],
        percentile_keys: %w[pctile.proximity.npl P_PNPL],
        threshold: 80,
        percent_value: false
      },
      {
        key: "hazwaste",
        label: "Hazardous Waste (TSDF) Proximity",
        ceramic_relevance: "Proximity to RCRA treatment, storage, and disposal facilities.",
        value_keys: %w[proximity.tsdf PTSDF tsdf],
        percentile_keys: %w[pctile.proximity.tsdf P_PTSDF],
        threshold: 80,
        percent_value: false
      },
      {
        key: "rmp",
        label: "Risk Management Plan (RMP) Facilities",
        ceramic_relevance: "Proximity to facilities storing regulated toxic or flammable chemicals.",
        value_keys: %w[proximity.rmp PRMP rmp],
        percentile_keys: %w[pctile.proximity.rmp P_PRMP],
        threshold: 80,
        percent_value: false
      },
      {
        key: "ust",
        label: "Underground Storage Tanks (UST/LUST)",
        ceramic_relevance: "Density of underground fuel/chemical tanks and leaking tank sites.",
        value_keys: %w[ust UST],
        percentile_keys: %w[pctile.ust P_UST],
        threshold: 80,
        percent_value: false
      },
      {
        key: "wastewater",
        label: "Wastewater Discharge (NPDES)",
        ceramic_relevance: "Relevant to creek/floodplain clay: proximity to permitted water discharges.",
        value_keys: %w[proximity.npdes PWDIS npdes],
        percentile_keys: %w[pctile.proximity.npdes P_PWDIS],
        threshold: 80,
        percent_value: false
      },
      {
        key: "traffic",
        label: "Traffic Proximity (Roadside Fallout)",
        ceramic_relevance: "Correlates with legacy leaded-gasoline, brake-wear, and tire-dust soil fallout.",
        value_keys: %w[traffic.score PTRAF traffic],
        percentile_keys: %w[pctile.traffic.score P_PTRAF],
        threshold: 80,
        percent_value: false
      }
    ].freeze

    def self.lookup(lat:, lng:, buffer_miles: DEFAULT_BUFFER_MI, use_cache: true, **options)
      new(**options).lookup(lat: lat, lng: lng, buffer_miles: buffer_miles, use_cache: use_cache)
    end

    def self.cache_key_for(lat, lng, buffer_miles = DEFAULT_BUFFER_MI)
      lat_b = ((Float(lat) / 0.005).round * 0.005).round(3)
      lng_b = ((Float(lng) / 0.005).round * 0.005).round(3)
      "pedp_ejam:v1:#{lat_b}:#{lng_b}:#{Float(buffer_miles).round(1)}"
    end

    def self.read_cached(lat:, lng:, buffer_miles: DEFAULT_BUFFER_MI)
      Rails.cache.read(cache_key_for(lat, lng, buffer_miles))
    end

    def self.write_cached(lat:, lng:, result:, buffer_miles: DEFAULT_BUFFER_MI)
      return unless result&.status == "ok"

      Rails.cache.write(cache_key_for(lat, lng, buffer_miles), result, expires_in: CACHE_TTL)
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

    def lookup(lat:, lng:, buffer_miles: DEFAULT_BUFFER_MI, use_cache: true)
      lat_f = parse_coord(lat, -90.0, 90.0)
      lng_f = parse_coord(lng, -180.0, 180.0)
      raise ArgumentError, "Invalid coordinates" if lat_f.nil? || lng_f.nil?

      buffer_f = parse_buffer(buffer_miles)
      report_url = format("https://api.ejanalysis.com/report?lat=%.5f&lon=%.5f", lat_f, lng_f)

      unless Locations::Directory.us_coordinates?(lat_f, lng_f)
        return Result.new(
          status: "outside_us",
          buffer_miles: buffer_f,
          source_name: SOURCE_NAME,
          portal_url: PORTAL_URL,
          report_url: nil,
          indicators: [],
          elevated_count: 0,
          message: "PEDP EJScreen / EJAM indicators cover US Census block groups only."
        )
      end

      cache_key = cache_key_for(lat_f, lng_f, buffer_f)
      if use_cache && (cached = Rails.cache.read(cache_key))
        return cached
      end

      payload = post_ejam_data(lat_f, lng_f, buffer_f)
      metrics = extract_metrics_hash(payload)
      if metrics.empty?
        return unavailable_result(buffer_f, report_url, "Community EJAM API returned no block-group metrics for this coordinate.")
      end

      indicators = build_indicators(metrics)
      if indicators.empty?
        return unavailable_result(buffer_f, report_url, "Community EJAM API returned an unrecognized payload format.")
      end

      elevated_count = indicators.count { |ind| ind[:elevated] }
      result = Result.new(
        status: "ok",
        buffer_miles: buffer_f,
        source_name: SOURCE_NAME,
        portal_url: PORTAL_URL,
        report_url: report_url,
        indicators: indicators,
        elevated_count: elevated_count,
        message: "1-mile community buffer summary via Public Environmental Data Partners (PEDP EJAM / EJScreen v2.3 archive)."
      )

      Rails.cache.write(cache_key, result, expires_in: CACHE_TTL) if use_cache
      result
    rescue StandardError => e
      @logger&.warn("[Clients::PedpEjscreenClient] lookup failed for (#{lat}, #{lng}): #{e.class}: #{e.message}")
      unavailable_result(buffer_f || DEFAULT_BUFFER_MI, report_url, "Community EJAM API is temporarily unreachable; you can still open the PEDP EJScreen mirror directly.")
    end

    private

    def build_connection
      return @connection if @connection

      Faraday.new(url: BASE_URL) do |f|
        f.options.open_timeout = @open_timeout
        f.options.timeout = @timeout
        f.headers["Content-Type"] = "application/json"
        f.headers["Accept"] = "application/json"
        f.headers["User-Agent"] = "DCITailor/1.0 (+https://dci-tailor.glazecalcapp.com)"
        f.adapter Faraday.default_adapter
      end
    end

    def post_ejam_data(lat, lng, buffer_miles)
      body = {
        sites: [ { lat: lat.round(5), lon: lng.round(5) } ],
        buffer: buffer_miles
      }.to_json

      resp = build_connection.post(DATA_PATH, body)
      raise "HTTP #{resp.status}" unless resp.status >= 200 && resp.status < 300

      raw = resp.body.to_s.strip
      raise "Empty response" if raw.empty? || raw.start_with?("<")

      JSON.parse(raw)
    end

    def extract_metrics_hash(payload)
      candidate = if payload.is_a?(Hash)
        overall = payload["results_overall"]
        bysite = payload["results_bysite"]
        if overall.is_a?(Hash)
          overall
        elsif overall.is_a?(Array) && overall.first.is_a?(Hash)
          overall.first
        elsif bysite.is_a?(Array) && bysite.first.is_a?(Hash)
          bysite.first
        elsif bysite.is_a?(Hash)
          bysite
        else
          payload
        end
      elsif payload.is_a?(Array) && payload.first.is_a?(Hash)
        payload.first
      end

      candidate.is_a?(Hash) ? candidate.transform_keys(&:to_s) : {}
    end

    def build_indicators(metrics)
      INDICATOR_SPECS.filter_map do |spec|
        raw_val = first_numeric(metrics, spec[:value_keys])
        pct = normalize_percentile(first_numeric(metrics, spec[:percentile_keys]))
        next if raw_val.nil? && pct.nil?

        display = format_display_value(raw_val, percent_value: spec[:percent_value])
        elevated = !pct.nil? && pct >= spec[:threshold]

        {
          key: spec[:key],
          label: spec[:label],
          ceramic_relevance: spec[:ceramic_relevance],
          raw_value: raw_val,
          display_value: display,
          us_percentile: pct,
          elevated: elevated
        }
      end
    end

    def first_numeric(hash, keys)
      keys.each do |key|
        next unless hash.key?(key)

        val = hash[key]
        next if val.nil?

        num = Float(val)
        return num if num.finite?
      rescue ArgumentError, TypeError
        next
      end
      nil
    end

    def normalize_percentile(raw)
      return nil if raw.nil?

      pct = raw > 0.0 && raw <= 1.0 ? raw * 100.0 : raw
      pct.round.clamp(0, 100)
    end

    def format_display_value(raw, percent_value:)
      return "—" if raw.nil?

      if percent_value
        pct = raw >= 0.0 && raw <= 1.0 ? raw * 100.0 : raw
        "#{pct.round}%"
      elsif raw >= 100.0
        raw.round(0).to_i.to_s
      elsif raw >= 1.0
        format("%.1f", raw)
      else
        format("%.2f", raw)
      end
    end

    def unavailable_result(buffer_miles, report_url, message)
      Result.new(
        status: "unavailable",
        buffer_miles: buffer_miles,
        source_name: SOURCE_NAME,
        portal_url: PORTAL_URL,
        report_url: report_url,
        indicators: [],
        elevated_count: 0,
        message: message
      )
    end

    def cache_key_for(lat, lng, buffer_miles)
      self.class.cache_key_for(lat, lng, buffer_miles)
    end

    def parse_coord(val, min, max)
      return nil if val.nil?

      num = Float(val)
      return nil unless num.finite? && num.between?(min, max)

      num
    rescue ArgumentError, TypeError
      nil
    end

    def parse_buffer(raw)
      val = Float(raw)
      val.finite? ? val.clamp(0.5, 10.0) : DEFAULT_BUFFER_MI
    rescue ArgumentError, TypeError
      DEFAULT_BUFFER_MI
    end
  end
end
