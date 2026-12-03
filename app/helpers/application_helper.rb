# frozen_string_literal: true

module ApplicationHelper
  def glazecalc_url
    ENV.fetch("GLAZECALC_URL", "https://glazecalcapp.com")
  end

  def kiln_designer_url
    ENV.fetch("KILN_DESIGNER_URL", "https://kilndesigner.glazecalcapp.com")
  end

  def nav_context_params(include_material: false, include_target: false)
    ctx = {
      lat: @lat,
      lng: @lng,
      location_label: @location_label,
      location_key: @location_key
    }
    if include_material
      ctx[:material] = @material.presence || @target_info&.dig(:material)
      ctx[:use] = @use.presence || @target_info&.dig(:use)
    end
    if include_target
      ctx[:target] = @target.presence
    end
    ctx.compact_blank
  end

  def assay_glazy_csv(assay)
    keys = if assay.sio2_reconstructed?
      %w[Al2O3 Fe2O3 CaO MgO K2O Na2O TiO2 P2O5 MnO]
    else
      %w[SiO2 Al2O3 Fe2O3 CaO MgO K2O Na2O TiO2 P2O5 MnO LOI]
    end
    present_keys = keys.select { |ox| assay.oxide_value(ox).present? }
    return "" if present_keys.empty?

    header = present_keys.join(",")
    values = present_keys.map { |ox| format("%.2f", assay.oxide_value(ox)) }.join(",")
    "#{header}\n#{values}"
  end

  def google_maps_satellite_embed_url(lat, lng, zoom: 15)
    lat_f = valid_coord(lat, -90.0, 90.0)
    lng_f = valid_coord(lng, -180.0, 180.0)
    return nil if lat_f.nil? || lng_f.nil?

    z = zoom.to_i.clamp(3, 19)
    "https://maps.google.com/maps?q=#{format('%.5f', lat_f)},#{format('%.5f', lng_f)}&t=k&z=#{z}&output=embed"
  end

  def google_maps_satellite_url(lat, lng, zoom: 16)
    lat_f = valid_coord(lat, -90.0, 90.0)
    lng_f = valid_coord(lng, -180.0, 180.0)
    return nil if lat_f.nil? || lng_f.nil?

    z = zoom.to_i.clamp(3, 19)
    "https://www.google.com/maps?q=#{format('%.5f', lat_f)},#{format('%.5f', lng_f)}&t=k&z=#{z}"
  end

  def google_maps_search_url(query)
    q = query.to_s.strip
    return "https://www.google.com/maps" if q.empty?

    "https://www.google.com/maps/search/?api=1&query=#{ERB::Util.url_encode(q)}"
  end

  def format_distance_km(record)
    return nil unless record.respond_to?(:has_attribute?) && record.has_attribute?(:distance_meters)

    meters = record.read_attribute(:distance_meters)
    return nil if meters.nil?

    km = (meters.to_f / 1000.0).round(1)
    "#{number_with_precision(km, precision: 1, strip_insignificant_zeros: true)} km"
  end

  def source_badge_label(source)
    case source.to_s
    when "usgs_ngdb" then "USGS NGDB"
    when "usgs_ds801" then "USGS DS-801 XRD"
    when "usgs_mrds" then "USGS MRDS"
    when "osm_overpass" then "OpenStreetMap Quarry"
    when "bc_minfile" then "BC MINFILE"
    when "egdi_minerals4eu" then "EGDI Europe"
    when "pnw_curated_atlas" then "Regional Survey Reference"
    when "intl_curated_atlas" then "International Survey Reference"
    when "intl_ceramic_atlas" then "Published Ceramic Literature"
    when "foregs_gemas" then "FOREGS / GEMAS Europe"
    when "bgs_uk" then "BGS United Kingdom"
    when "bgr_germany" then "BGR Germany"
    when "brgm_france" then "BRGM France"
    when "dov_belgium" then "DOV Belgium"
    when "gba_austria" then "GeoSphere Austria"
    when "swisstopo_ch" then "swisstopo Switzerland"
    when "gsi_tellus" then "Tellus Ireland / NI"
    when "sgu_sweden" then "SGU Sweden"
    when "gtk_finland" then "GTK Finland"
    when "ngu_norway" then "NGU Norway"
    when "geus_denmark" then "GEUS Denmark"
    when "tno_pdok_nl" then "TNO / PDOK Netherlands"
    when "kigam_korea" then "KIGAM Korea"
    when "ga_ozchem" then "GA OZCHEM Australia"
    when "gns_petlab" then "GNS Petlab NZ"
    when "gsj_japan" then "GSJ AIST Japan"
    when "nrcan_canada" then "NRCan Canada"
    when "cgs_south_africa" then "CGS South Africa"
    when "earthchem" then "EarthChem"
    when "georoc" then "GEOROC 2.0"
    when "navdat" then "NAVDAT"
    when "mindat" then "Mindat.org"
    else source.to_s.tr("_", " ").upcase
    end
  end

  private

  def valid_coord(val, min, max)
    return nil if val.blank?

    num = Float(val)
    return nil unless num.finite? && num.between?(min, max)

    num
  rescue ArgumentError, TypeError
    nil
  end
end
