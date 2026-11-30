# frozen_string_literal: true

module PetrologyChartsHelper
  ACNK_MINERAL_ANCHORS = [
    { label: "Kaolinite",   a: 100.0, cn: 0.0,  k: 0.0,  dx: 0,   dy: -10, color: "#963B1D" },
    { label: "Smectite",    a: 75.0,  cn: 18.0, k: 7.0,  dx: -28, dy: -6,  color: "#8A5A12" },
    { label: "Illite",      a: 75.0,  cn: 4.0,  k: 21.0, dx: 22,  dy: -6,  color: "#1F5C4A" },
    { label: "Plagioclase", a: 50.0,  cn: 50.0, k: 0.0,  dx: -32, dy: 4,   color: "#57534E" },
    { label: "K-Feldspar",  a: 50.0,  cn: 0.0,  k: 50.0, dx: 30,  dy: 4,   color: "#57534E" },
    { label: "UCC",         a: 52.8,  cn: 35.8, k: 11.4, dx: 0,   dy: 13,  color: "#1E4E79" }
  ].freeze

  # Winkler (1954) ceramic body forming suitability zones in (Clay%, Sand%, Silt%) coordinates.
  WINKLER_ZONES = [
    {
      code: "III",
      label: "Winkler III · Brick / Heavy Ware",
      fill: "#EFE0D6",
      stroke: "#C49A80",
      vertices: [ [ 20.0, 65.0, 15.0 ], [ 20.0, 35.0, 45.0 ], [ 8.0, 45.0, 47.0 ], [ 8.0, 72.0, 20.0 ] ].freeze
    },
    {
      code: "II",
      label: "Winkler II · Tile & Extruded",
      fill: "#F3E5C8",
      stroke: "#C9A255",
      vertices: [ [ 32.0, 45.0, 23.0 ], [ 32.0, 18.0, 50.0 ], [ 15.0, 30.0, 55.0 ], [ 15.0, 55.0, 30.0 ] ].freeze
    },
    {
      code: "I",
      label: "Winkler I · Wheel-Throwing / Thin-Walled",
      fill: "#D8EDE3",
      stroke: "#2F6F5E",
      vertices: [ [ 42.0, 26.0, 32.0 ], [ 42.0, 14.0, 44.0 ], [ 23.0, 24.0, 53.0 ], [ 23.0, 43.0, 34.0 ] ].freeze
    }
  ].freeze

  TAS_SHORT_LABELS = {
    "F"  => "Foidite",
    "Pc" => "Picro",
    "U1" => "Tephrite",
    "U2" => "Phonoteph.",
    "U3" => "Tephriphon.",
    "Ph" => "Phonolite",
    "B"  => "Basalt",
    "S1" => "Trachybas.",
    "S2" => "Bas. Trachy.",
    "S3" => "Trachyand.",
    "T"  => "Trachyte",
    "O1" => "Bas. And.",
    "O2" => "Andesite",
    "O3" => "Dacite",
    "R"  => "Rhyolite"
  }.freeze

  def petrology_ternary_geometry(width: 380, height: 325, padding: 44)
    avail_w = [ width.to_f - (2.0 * padding.to_f), 20.0 ].max
    avail_h = [ height.to_f - (2.0 * padding.to_f), 20.0 ].max
    sqrt3_half = Math.sqrt(3.0) / 2.0

    side = [ avail_w, avail_h / sqrt3_half ].min
    tri_height = side * sqrt3_half
    left_x = (width.to_f - side) / 2.0
    right_x = left_x + side
    top_y = (height.to_f - tri_height) / 2.0 + 4.0
    bottom_y = top_y + tri_height

    {
      width: width.to_f,
      height: height.to_f,
      side: side,
      tri_height: tri_height,
      left_x: left_x.round(2),
      right_x: right_x.round(2),
      top_x: (left_x + (0.5 * side)).round(2),
      top_y: top_y.round(2),
      bottom_y: bottom_y.round(2)
    }
  end

  # Converts (top_a, left_b, right_c) percentages into 2D SVG { x:, y: } coordinates.
  def petrology_ternary_point(pct_a, pct_b, pct_c, geom)
    a_raw = [ pct_a.to_f, 0.0 ].max
    b_raw = [ pct_b.to_f, 0.0 ].max
    c_raw = [ pct_c.to_f, 0.0 ].max
    sum = a_raw + b_raw + c_raw

    if sum.positive?
      a = a_raw / sum
      c = c_raw / sum
    else
      a = 1.0 / 3.0
      c = 1.0 / 3.0
    end

    x = geom[:left_x] + (geom[:side] * (c + (0.5 * a)))
    y = geom[:bottom_y] - (geom[:tri_height] * a)
    { x: x.round(2), y: y.round(2) }
  end

  def acnk_ternary_svg_data(assay_result, sample: nil, weathering: nil, regional_assays: nil)
    return nil unless assay_result&.oxides.present?

    weathering ||= Chemistry::WeatheringIndicesService.call(assay_result.oxides)
    return nil unless weathering&.a_cn_k

    geom = petrology_ternary_geometry(width: 380, height: 325, padding: 46)
    sample_pt = petrology_ternary_point(weathering.a_cn_k[:a], weathering.a_cn_k[:cn], weathering.a_cn_k[:k], geom)

    grid_lines = [ 20, 40, 60, 80 ].flat_map do |pct|
      rem = 100.0 - pct
      a1 = petrology_ternary_point(pct, rem, 0, geom)
      a2 = petrology_ternary_point(pct, 0, rem, geom)
      b1 = petrology_ternary_point(rem, pct, 0, geom)
      b2 = petrology_ternary_point(0, pct, rem, geom)
      c1 = petrology_ternary_point(rem, 0, pct, geom)
      c2 = petrology_ternary_point(0, rem, pct, geom)
      [
        { x1: a1[:x], y1: a1[:y], x2: a2[:x], y2: a2[:y] },
        { x1: b1[:x], y1: b1[:y], x2: b2[:x], y2: b2[:y] },
        { x1: c1[:x], y1: c1[:y], x2: c2[:x], y2: c2[:y] }
      ]
    end

    feldspar_left = petrology_ternary_point(50.0, 50.0, 0.0, geom)
    feldspar_right = petrology_ternary_point(50.0, 0.0, 50.0, geom)
    clay_left = petrology_ternary_point(75.0, 25.0, 0.0, geom)
    clay_right = petrology_ternary_point(75.0, 0.0, 25.0, geom)

    anchors = ACNK_MINERAL_ANCHORS.map do |anc|
      pt = petrology_ternary_point(anc[:a], anc[:cn], anc[:k], geom)
      anc.merge(x: pt[:x], y: pt[:y])
    end

    reg_source = regional_assays.nil? ? load_petrology_regional_assays(sample) : regional_assays
    regional_pts = Array(reg_source).filter_map do |ref|
      coords = Chemistry::WeatheringIndicesService.acnk_coordinates(ref.oxides)
      next unless coords

      pt = petrology_ternary_point(coords[:a], coords[:cn], coords[:k], geom)
      { x: pt[:x], y: pt[:y], label: ref.display_title }
    end

    {
      weathering: weathering,
      geom: geom,
      grid_lines: grid_lines,
      feldspar_join: { x1: feldspar_left[:x], y1: feldspar_left[:y], x2: feldspar_right[:x], y2: feldspar_right[:y] },
      clay_join: { x1: clay_left[:x], y1: clay_left[:y], x2: clay_right[:x], y2: clay_right[:y] },
      anchors: anchors,
      regional_points: regional_pts,
      sample_point: sample_pt
    }
  end

  def tas_diagram_svg_data(assay_result, sample: nil, weathering: nil, regional_assays: nil)
    return nil unless assay_result&.oxides.present?

    weathering ||= Chemistry::WeatheringIndicesService.call(assay_result.oxides)
    return nil unless weathering&.tas_sio2

    width = 410.0
    height = 325.0
    pad = { left: 42.0, right: 16.0, top: 18.0, bottom: 40.0 }
    plot_w = width - pad[:left] - pad[:right]
    plot_h = height - pad[:top] - pad[:bottom]
    min_si = 35.0
    max_si = 85.0
    min_alk = 0.0
    max_alk = 18.0

    map_xy = lambda do |si, alk|
      clamped_si = si.to_f.clamp(min_si, max_si)
      clamped_alk = alk.to_f.clamp(min_alk, max_alk)
      x = pad[:left] + (((clamped_si - min_si) / (max_si - min_si)) * plot_w)
      y = pad[:top] + plot_h - (((clamped_alk - min_alk) / (max_alk - min_alk)) * plot_h)
      { x: x.round(2), y: y.round(2) }
    end

    fields = Chemistry::WeatheringIndicesService::TAS_FIELDS.map do |field|
      pts = field[:vertices].map { |si, alk| map_xy.call(si, alk) }
      cx = (pts.sum { |p| p[:x] } / pts.size.to_f).round(1)
      cy = (pts.sum { |p| p[:y] } / pts.size.to_f).round(1)
      {
        code: field[:code],
        short_label: TAS_SHORT_LABELS.fetch(field[:code], field[:volcanic]),
        volcanic: field[:volcanic],
        plutonic: field[:plutonic],
        active: field[:volcanic] == weathering.tas_volcanic_name,
        points_attr: pts.map { |p| "#{p[:x]},#{p[:y]}" }.join(" "),
        cx: cx,
        cy: cy
      }
    end

    # Exact Irvine & Baragar (1971, Appendix II) 6th-order alkaline/subalkaline curve
    ib_pts = (1.0..9.8).step(0.4).map do |alk|
      si = Chemistry::WeatheringIndicesService.irvine_baragar_sio2(alk)
      pt = map_xy.call(si, alk)
      "#{pt[:x]},#{pt[:y]}"
    end.join(" ")

    reg_source = regional_assays.nil? ? load_petrology_regional_assays(sample) : regional_assays
    regional_pts = Array(reg_source).filter_map do |ref|
      tas = Chemistry::WeatheringIndicesService.tas_coordinates(ref.oxides)
      next unless tas && tas[:sio2].between?(min_si, max_si) && tas[:alkalis].between?(min_alk, max_alk)

      pt = map_xy.call(tas[:sio2], tas[:alkalis])
      { x: pt[:x], y: pt[:y], label: "#{ref.display_title} (#{tas[:volcanic]})" }
    end

    sample_pt = map_xy.call(weathering.tas_sio2, weathering.tas_alkalis)

    {
      weathering: weathering,
      width: width,
      height: height,
      left: pad[:left],
      right: width - pad[:right],
      top: pad[:top],
      bottom: height - pad[:bottom],
      plot_w: plot_w,
      plot_h: plot_h,
      x_ticks: [ 40, 45, 52, 57, 63, 69, 77, 85 ].map { |v| { val: v, x: map_xy.call(v, 0)[:x] } },
      y_ticks: [ 0, 4, 8, 12, 16 ].map { |v| { val: v, y: map_xy.call(35, v)[:y] } },
      fields: fields,
      ib_polyline: ib_pts,
      regional_points: regional_pts,
      sample_point: sample_pt
    }
  end

  def winkler_texture_ternary_svg_data(soil_profile)
    return nil unless soil_profile.present?

    horizons = Array(soil_profile.horizons).select do |h|
      h.is_a?(Hash) && h["clay_pct"].present? && h["silt_pct"].present? && h["sand_pct"].present?
    end
    return nil if horizons.empty?

    geom = petrology_ternary_geometry(width: 380, height: 315, padding: 44)
    best_hz = horizons.max_by { |h| [ h["clay_pct"].to_f, -(h["top_cm"].to_f) ] }

    zones = WINKLER_ZONES.map do |zone|
      pts = zone[:vertices].map { |c, sa, si| petrology_ternary_point(c, sa, si, geom) }
      zone.merge(pts: pts, points_attr: pts.map { |p| "#{p[:x]},#{p[:y]}" }.join(" "))
    end

    horizon_pts = horizons.map do |h|
      pt = petrology_ternary_point(h["clay_pct"], h["sand_pct"], h["silt_pct"], geom)
      is_best = best_hz.equal?(h)
      {
        hzname: h["hzname"].presence || "Hz",
        clay: h["clay_pct"].to_f.round(1),
        sand: h["sand_pct"].to_f.round(1),
        silt: h["silt_pct"].to_f.round(1),
        best: is_best,
        x: pt[:x],
        y: pt[:y]
      }
    end

    best_pt = horizon_pts.find { |p| p[:best] }
    winkler_assessment = if best_pt
      total_tex = [ best_pt[:clay] + best_pt[:sand] + best_pt[:silt], 1.0 ].max
      c_norm = (best_pt[:clay] / total_tex) * 100.0
      sa_norm = (best_pt[:sand] / total_tex) * 100.0
      si_norm = (best_pt[:silt] / total_tex) * 100.0
      matched_zone = zones.reverse.find { |z| svg_point_in_polygon?(best_pt[:x], best_pt[:y], z[:pts]) }

      if matched_zone
        case matched_zone[:code]
        when "I" then "Winkler Zone I — Prime Wheel-Throwing & Thin-Walled Ceramic Body"
        when "II" then "Winkler Zone II — Tile, Slab & Extruded Body"
        else "Winkler Zone III — Heavy Brick / Structural Body"
        end
      elsif c_norm > 42.0
        "Fat / High-Shrinkage Clay (>42% clay) — add 15–25% sand or grog to enter Winkler Zone I"
      elsif si_norm > 55.0
        "Silty / Short Loessic Body (#{si_norm.round(0)}% silt) — blend 15–25% plastic stoneware clay to enter Winkler Zone I/II"
      elsif sa_norm < 20.0
        "Clayey Silt / Low-Sand Body (#{si_norm.round(0)}% silt, #{sa_norm.round(0)}% sand) — temper with 15–20% fine sand or grog to enter Winkler Zone I"
      else
        "Lean / Sandy Body — levigate coarse sand or blend plastic clay"
      end
    end

    {
      geom: geom,
      zones: zones,
      horizons: horizon_pts,
      trajectory_points: horizon_pts.map { |p| "#{p[:x]},#{p[:y]}" }.join(" "),
      assessment: winkler_assessment
    }
  end

  # Builds server-rendered inline SVG geometry for the Giordano, Russell & Dingwell (2008)
  # non-Arrhenian Vogel-Fulcher-Tammann (VFT) melt viscosity curve across 900-1400 °C
  # (log10 eta = 0..8 Pa·s) with Orton Standard Cone markers and Mature Glaze Melt Corridor.
  def vft_viscosity_svg_data(melt_physics, target_cone: nil, comparison_melt: nil)
    return nil unless melt_physics&.grd_applicable && melt_physics.vft_b.present? && melt_physics.vft_c.present?

    width = 460.0
    height = 236.0
    pad = { left: 42.0, right: 16.0, top: 22.0, bottom: 34.0 }
    plot_w = width - pad[:left] - pad[:right]
    plot_h = height - pad[:top] - pad[:bottom]
    min_t = 900.0
    max_t = 1400.0
    min_eta = 0.0
    max_eta = 8.0

    map_x = ->(t_c) { (pad[:left] + (((t_c.to_f - min_t) / (max_t - min_t)) * plot_w)).round(2) }
    map_y = ->(eta) { (pad[:top] + (((max_eta - eta.to_f) / (max_eta - min_eta)) * plot_h)).round(2) }

    curve_points = (900..1400).step(10).filter_map do |t_c|
      eta = melt_physics.log10_eta_at_celsius(t_c)
      next if eta.nil? || eta < -2.0 || eta > 14.0

      "#{map_x.call(t_c)},#{map_y.call(eta)}"
    end.join(" ")

    comp_points = if comparison_melt&.grd_applicable && comparison_melt.vft_b.present?
      (900..1400).step(10).filter_map do |t_c|
        eta = comparison_melt.log10_eta_at_celsius(t_c)
        next if eta.nil? || eta < -2.0 || eta > 14.0

        "#{map_x.call(t_c)},#{map_y.call(eta)}"
      end.join(" ")
    end

    cone_specs = [
      [ "06", "Δ06", 999.0,  0.0 ],
      [ "04", "Δ04", 1060.0, 0.0 ],
      [ "6",  "Δ6",  1222.0, 0.0 ],
      [ "10", "Δ10", 1305.0, -4.0 ],
      [ "12", "Δ12", 1326.0, 6.0 ]
    ]
    cones = cone_specs.map do |code, short, temp_c, label_dx|
      eta = melt_physics.log10_eta_at_celsius(temp_c)
      in_frame = !eta.nil? && eta.between?(min_eta, max_eta)
      {
        code: code,
        short_label: short,
        temp_c: temp_c.to_i,
        x: map_x.call(temp_c),
        label_x: (map_x.call(temp_c) + label_dx).round(2),
        eta: eta ? eta.round(2) : nil,
        y: in_frame ? map_y.call(eta) : nil,
        active: target_cone.to_s == code
      }
    end

    corridor_top = map_y.call(4.0)
    corridor_bottom = map_y.call(2.3)

    {
      clip_id: "vft-clip-#{melt_physics.object_id}",
      width: width,
      height: height,
      left: pad[:left],
      right: width - pad[:right],
      top: pad[:top],
      bottom: height - pad[:bottom],
      plot_w: plot_w,
      plot_h: plot_h,
      corridor_y: corridor_top,
      corridor_h: (corridor_bottom - corridor_top).round(2),
      runny_y: corridor_bottom,
      runny_h: (height - pad[:bottom] - corridor_bottom).round(2),
      x_ticks: [ 900, 1000, 1100, 1200, 1300, 1400 ].map { |t| { val: t, x: map_x.call(t) } },
      y_ticks: [ 0, 2, 4, 6, 8 ].map { |e| { val: e, y: map_y.call(e) } },
      curve_polyline: curve_points,
      comparison_polyline: comp_points.presence,
      cones: cones
    }
  end

  private

  def svg_point_in_polygon?(px, py, pts)
    inside = false
    n = pts.length
    j = n - 1
    (0...n).each do |i|
      xi = pts[i][:x]
      yi = pts[i][:y]
      xj = pts[j][:x]
      yj = pts[j][:y]

      dx = xj - xi
      dy = yj - yi
      seg_len_sq = (dx * dx) + (dy * dy)
      if seg_len_sq.positive?
        t = (((px - xi) * dx) + ((py - yi) * dy)) / seg_len_sq.to_f
        if t.between?(0.0, 1.0)
          dist_sq = ((px - (xi + (t * dx)))**2) + ((py - (yi + (t * dy)))**2)
          return true if dist_sq <= 0.25
        end
      end

      if (yi > py) != (yj > py)
        x_int = ((xj - xi) * (py - yi) / (yj - yi).to_f) + xi
        inside = !inside if px <= x_int
      end
      j = i
    end
    inside
  end

  def load_petrology_regional_assays(sample)
    return [] unless sample.respond_to?(:latitude) && sample.latitude.present? && sample.longitude.present?
    return [] if sample.respond_to?(:wood_ash?) && sample.wood_ash?

    ReferenceAssay
      .publicly_visible
      .within_radius(sample.latitude, sample.longitude, 50_000)
      .ordered_by_distance(sample.latitude, sample.longitude)
      .limit(24)
      .to_a
  rescue StandardError
    []
  end
end
