# frozen_string_literal: true

module Locations
  # Curated searchable global directory of cities and regions, plus coordinate
  # parsing and geodesic distance helpers. Contains no single default starting city.
  class Directory
    EARTH_RADIUS_KM = 6371.0088

    ENTRIES = [
      # North America
      { key: "seattle_wa", name: "Seattle", region: "Washington", country: "USA", lat: 47.6062, lng: -122.3321 },
      { key: "portland_or", name: "Portland", region: "Oregon", country: "USA", lat: 45.5152, lng: -122.6784 },
      { key: "bellingham_wa", name: "Bellingham", region: "Washington", country: "USA", lat: 48.7519, lng: -122.4787 },
      { key: "spokane_wa", name: "Spokane", region: "Washington", country: "USA", lat: 47.6588, lng: -117.4260 },
      { key: "eugene_or", name: "Eugene", region: "Oregon", country: "USA", lat: 44.0521, lng: -123.0868 },
      { key: "san_francisco_ca", name: "San Francisco", region: "California", country: "USA", lat: 37.7749, lng: -122.4194 },
      { key: "los_angeles_ca", name: "Los Angeles", region: "California", country: "USA", lat: 34.0522, lng: -118.2437 },
      { key: "santa_fe_nm", name: "Santa Fe", region: "New Mexico", country: "USA", lat: 35.6870, lng: -105.9378 },
      { key: "tucson_az", name: "Tucson", region: "Arizona", country: "USA", lat: 32.2226, lng: -110.9747 },
      { key: "denver_co", name: "Denver", region: "Colorado", country: "USA", lat: 39.7392, lng: -104.9903 },
      { key: "salt_lake_city_ut", name: "Salt Lake City", region: "Utah", country: "USA", lat: 40.7608, lng: -111.8910 },
      { key: "austin_tx", name: "Austin", region: "Texas", country: "USA", lat: 30.2672, lng: -97.7431 },
      { key: "minneapolis_mn", name: "Minneapolis", region: "Minnesota", country: "USA", lat: 44.9778, lng: -93.2650 },
      { key: "chicago_il", name: "Chicago", region: "Illinois", country: "USA", lat: 41.8781, lng: -87.6298 },
      { key: "columbus_oh", name: "Columbus", region: "Ohio", country: "USA", lat: 39.9612, lng: -82.9988 },
      { key: "asheville_nc", name: "Asheville", region: "North Carolina", country: "USA", lat: 35.5951, lng: -82.5515 },
      { key: "macon_ga", name: "Macon", region: "Georgia", country: "USA", lat: 32.8407, lng: -83.6324 },
      { key: "pittsburgh_pa", name: "Pittsburgh", region: "Pennsylvania", country: "USA", lat: 40.4406, lng: -79.9959 },
      { key: "boston_ma", name: "Boston", region: "Massachusetts", country: "USA", lat: 42.3601, lng: -71.0589 },
      { key: "burlington_vt", name: "Burlington", region: "Vermont", country: "USA", lat: 44.4759, lng: -73.2121 },
      { key: "new_york_ny", name: "New York", region: "New York", country: "USA", lat: 40.7128, lng: -74.0060 },
      { key: "anchorage_ak", name: "Anchorage", region: "Alaska", country: "USA", lat: 61.2181, lng: -149.9003 },
      { key: "honolulu_hi", name: "Honolulu", region: "Hawaii", country: "USA", lat: 21.3069, lng: -157.8583 },
      { key: "vancouver_bc", name: "Vancouver", region: "British Columbia", country: "Canada", lat: 49.2827, lng: -123.1207 },
      { key: "victoria_bc", name: "Victoria", region: "British Columbia", country: "Canada", lat: 48.4284, lng: -123.3656 },
      { key: "calgary_ab", name: "Calgary", region: "Alberta", country: "Canada", lat: 51.0447, lng: -114.0719 },
      { key: "toronto_on", name: "Toronto", region: "Ontario", country: "Canada", lat: 43.6532, lng: -79.3832 },
      { key: "montreal_qc", name: "Montreal", region: "Quebec", country: "Canada", lat: 45.5017, lng: -73.5673 },
      { key: "halifax_ns", name: "Halifax", region: "Nova Scotia", country: "Canada", lat: 44.6488, lng: -63.5752 },
      { key: "oaxaca_mx", name: "Oaxaca de Juárez", region: "Oaxaca", country: "Mexico", lat: 17.0732, lng: -96.7266 },
      { key: "mexico_city_mx", name: "Mexico City", region: "CDMX", country: "Mexico", lat: 19.4326, lng: -99.1332 },

      # UK & Europe
      { key: "stoke_uk", name: "Stoke-on-Trent", region: "Staffordshire", country: "United Kingdom", lat: 53.0027, lng: -2.1794 },
      { key: "st_austell_uk", name: "St Austell (Cornwall)", region: "Cornwall", country: "United Kingdom", lat: 50.3414, lng: -4.7873 },
      { key: "london_uk", name: "London", region: "England", country: "United Kingdom", lat: 51.5072, lng: -0.1276 },
      { key: "edinburgh_uk", name: "Edinburgh", region: "Scotland", country: "United Kingdom", lat: 55.9533, lng: -3.1883 },
      { key: "dublin_ie", name: "Dublin", region: "Leinster", country: "Ireland", lat: 53.3498, lng: -6.2603 },
      { key: "limoges_fr", name: "Limoges", region: "Nouvelle-Aquitaine", country: "France", lat: 45.8336, lng: 1.2611 },
      { key: "paris_fr", name: "Paris", region: "Île-de-France", country: "France", lat: 48.8566, lng: 2.3522 },
      { key: "koblenz_de", name: "Koblenz (Westerwald)", region: "Rhineland-Palatinate", country: "Germany", lat: 50.3569, lng: 7.5890 },
      { key: "meissen_de", name: "Meißen", region: "Saxony", country: "Germany", lat: 51.1636, lng: 13.4712 },
      { key: "munich_de", name: "Munich", region: "Bavaria", country: "Germany", lat: 48.1351, lng: 11.5820 },
      { key: "vienna_at", name: "Vienna", region: "Vienna", country: "Austria", lat: 48.2082, lng: 16.3738 },
      { key: "zurich_ch", name: "Zurich", region: "Zurich", country: "Switzerland", lat: 47.3769, lng: 8.5417 },
      { key: "amsterdam_nl", name: "Amsterdam", region: "North Holland", country: "Netherlands", lat: 52.3676, lng: 4.9041 },
      { key: "brussels_be", name: "Brussels", region: "Brussels", country: "Belgium", lat: 50.8503, lng: 4.3517 },
      { key: "copenhagen_dk", name: "Copenhagen", region: "Capital Region", country: "Denmark", lat: 55.6761, lng: 12.5683 },
      { key: "bornholm_dk", name: "Rønne (Bornholm)", region: "Bornholm", country: "Denmark", lat: 55.1009, lng: 14.7066 },
      { key: "gothenburg_se", name: "Gothenburg", region: "Västra Götaland", country: "Sweden", lat: 57.7089, lng: 11.9746 },
      { key: "oslo_no", name: "Oslo", region: "Oslo", country: "Norway", lat: 59.9139, lng: 10.7522 },
      { key: "helsinki_fi", name: "Helsinki", region: "Uusimaa", country: "Finland", lat: 60.1699, lng: 24.9384 },
      { key: "madrid_es", name: "Madrid", region: "Madrid", country: "Spain", lat: 40.4168, lng: -3.7038 },
      { key: "florence_it", name: "Florence (Faenza/Tuscany)", region: "Tuscany", country: "Italy", lat: 43.7696, lng: 11.2558 },

      # Asia-Pacific & Southern Hemisphere
      { key: "kyoto_jp", name: "Kyoto", region: "Kansai", country: "Japan", lat: 35.0116, lng: 135.7681 },
      { key: "seto_jp", name: "Seto (Mino / Aichi)", region: "Aichi", country: "Japan", lat: 35.2236, lng: 137.0842 },
      { key: "arita_jp", name: "Arita", region: "Saga", country: "Japan", lat: 33.1924, lng: 129.8981 },
      { key: "seoul_kr", name: "Seoul", region: "Seoul", country: "South Korea", lat: 37.5665, lng: 126.9780 },
      { key: "icheon_kr", name: "Icheon", region: "Gyeonggi", country: "South Korea", lat: 37.2720, lng: 127.4350 },
      { key: "melbourne_au", name: "Melbourne", region: "Victoria", country: "Australia", lat: -37.8136, lng: 144.9631 },
      { key: "sydney_au", name: "Sydney", region: "New South Wales", country: "Australia", lat: -33.8688, lng: 151.2093 },
      { key: "perth_au", name: "Perth", region: "Western Australia", country: "Australia", lat: -31.9505, lng: 115.8605 },
      { key: "brisbane_au", name: "Brisbane", region: "Queensland", country: "Australia", lat: -27.4705, lng: 153.0260 },
      { key: "auckland_nz", name: "Auckland", region: "Auckland", country: "New Zealand", lat: -36.8509, lng: 174.7645 },
      { key: "wellington_nz", name: "Wellington", region: "Wellington", country: "New Zealand", lat: -41.2865, lng: 174.7762 },
      { key: "cape_town_za", name: "Cape Town", region: "Western Cape", country: "South Africa", lat: -33.9249, lng: 18.4241 },
      { key: "johannesburg_za", name: "Johannesburg", region: "Gauteng", country: "South Africa", lat: -26.2041, lng: 28.0473 }
    ].map(&:freeze).freeze

    INDEX_BY_KEY = ENTRIES.index_by { |e| e[:key] }.freeze

    def self.all
      ENTRIES
    end

    def self.find(key)
      return nil if key.blank?

      INDEX_BY_KEY[key.to_s.strip]
    end

    def self.search(query, limit: 20)
      q = query.to_s.strip.downcase
      return ENTRIES.first(limit) if q.empty?

      tokens = q.split(/\s+/)
      ENTRIES.select do |entry|
        haystack = "#{entry[:name]} #{entry[:region]} #{entry[:country]}".downcase
        tokens.all? { |t| haystack.include?(t) }
      end.first(limit)
    end

    def self.format_label(entry)
      return "" if entry.nil?

      [ entry[:name], entry[:region], entry[:country] ].compact.uniq.join(", ")
    end

    # Parses "45.5152, -122.6784" or "45.5152 -122.6784" into [lat, lng].
    def self.parse_coordinates(raw)
      str = raw.to_s.strip
      return nil if str.empty?

      match = str.match(/\A(-?\d+(?:\.\d+)?)\s*[,;\s]\s*(-?\d+(?:\.\d+)?)\z/)
      return nil unless match

      lat = Float(match[1])
      lng = Float(match[2])
      return nil unless lat.finite? && lng.finite? && lat.between?(-90.0, 90.0) && lng.between?(-180.0, 180.0)

      [ lat.round(5), lng.round(5) ]
    rescue ArgumentError, TypeError
      nil
    end

    def self.parse_lat_lng(lat_raw, lng_raw)
      return nil if lat_raw.blank? || lng_raw.blank?

      lat = Float(lat_raw)
      lng = Float(lng_raw)
      return nil unless lat.finite? && lng.finite? && lat.between?(-90.0, 90.0) && lng.between?(-180.0, 180.0)

      [ lat.round(5), lng.round(5) ]
    rescue ArgumentError, TypeError
      nil
    end

    def self.us_coordinates?(lat, lng)
      return false unless lat.is_a?(Numeric) && lng.is_a?(Numeric)

      la = lat.to_f
      ln = lng.to_f
      return true if la.between?(51.0, 71.5) && ln.between?(-179.9, -129.9) # Alaska
      return true if la.between?(18.8, 22.5) && ln.between?(-160.5, -154.5) # Hawaii
      return false unless la.between?(24.3, 49.4) && ln.between?(-124.8, -66.9)

      # Piecewise northern US border excluding Vancouver/Victoria, southern Ontario (Toronto/Ottawa),
      # southern Quebec (Montreal), and Maritime Canada while preserving US border states.
      return false if la > 49.0 && ln < -95.15
      return false if la > 48.3 && ln.between?(-124.8, -123.15)
      return false if la > 49.38 && ln.between?(-95.15, -89.5)
      return false if la > 48.0 && ln.between?(-89.5, -83.5)
      return false if la > 46.5 && ln.between?(-83.5, -82.4)
      return false if la.between?(41.95, 42.325) && ln.between?(-83.09, -82.45) # Windsor / Essex County, ON
      return false if la > 43.0 && ln.between?(-82.4, -79.0)
      return false if la > 43.6 && ln.between?(-79.0, -76.2)
      return false if la > 45.01 && ln.between?(-76.2, -71.5)
      return false if la > 47.46 && ln.between?(-71.5, -66.9)
      return false if la > 45.15 && ln > -67.0

      true
    end

    def self.haversine_km(lat1, lng1, lat2, lng2)
      return nil if [ lat1, lng1, lat2, lng2 ].any?(&:nil?)

      rad = Math::PI / 180.0
      dlat = (lat2.to_f - lat1.to_f) * rad
      dlng = (lng2.to_f - lng1.to_f) * rad
      a = (Math.sin(dlat / 2.0)**2) +
        (Math.cos(lat1.to_f * rad) * Math.cos(lat2.to_f * rad) * (Math.sin(dlng / 2.0)**2))
      c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt([ 1.0 - a, 0.0 ].max))
      (EARTH_RADIUS_KM * c).round(1)
    end
  end
end
