# frozen_string_literal: true

module MethodologyHelper
  include PetrologyChartsHelper

  def methodology_crm_acnk_svg(evaluations)
    geom = petrology_ternary_geometry(width: 400, height: 340, padding: 48)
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

    feldspar_l = petrology_ternary_point(50.0, 50.0, 0.0, geom)
    feldspar_r = petrology_ternary_point(50.0, 0.0, 50.0, geom)
    clay_l = petrology_ternary_point(75.0, 25.0, 0.0, geom)
    clay_r = petrology_ternary_point(75.0, 0.0, 25.0, geom)

    acnk_offsets = {
      "usgs_rgm_2"  => [ -36, -6 ],
      "usgs_gsp_2"  => [ 7, -4 ],
      "nist_srm_70a" => [ 7, 10 ]
    }

    points = Array(evaluations).filter_map do |ev|
      coords = ev.weathering&.a_cn_k
      next unless coords

      pt = petrology_ternary_point(coords[:a], coords[:cn], coords[:k], geom)
      short = ev.crm.code.sub(/\A(?:USGS|NIST SRM)\s+/, "")
      dx, dy = acnk_offsets.fetch(ev.crm.key, [ 7, 3 ])
      {
        code: short,
        full_label: "#{ev.crm.code} (#{ev.crm.name}) — CIA #{ev.weathering.cia}",
        clay: ev.crm.material_category == "wild_clay",
        x: pt[:x],
        y: pt[:y],
        label_x: (pt[:x] + dx).round(1),
        label_y: (pt[:y] + dy).round(1)
      }
    end

    {
      geom: geom,
      grid_lines: grid_lines,
      feldspar_join: { x1: feldspar_l[:x], y1: feldspar_l[:y], x2: feldspar_r[:x], y2: feldspar_r[:y] },
      clay_join: { x1: clay_l[:x], y1: clay_l[:y], x2: clay_r[:x], y2: clay_r[:y] },
      points: points
    }
  end

  def methodology_crm_tas_svg(evaluations)
    width = 430.0
    height = 340.0
    pad = { left: 42.0, right: 16.0, top: 18.0, bottom: 42.0 }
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
        short_label: PetrologyChartsHelper::TAS_SHORT_LABELS.fetch(field[:code], field[:volcanic]),
        points_attr: pts.map { |p| "#{p[:x]},#{p[:y]}" }.join(" "),
        cx: cx,
        cy: cy
      }
    end

    ib_pts = (1.0..9.8).step(0.4).map do |alk|
      si = Chemistry::WeatheringIndicesService.irvine_baragar_sio2(alk)
      pt = map_xy.call(si, alk)
      "#{pt[:x]},#{pt[:y]}"
    end.join(" ")

    points = Array(evaluations).filter_map do |ev|
      next unless ev.crm.material_category == "crushed_rock" && !ev.crm.mineral_separate && ev.weathering&.tas_sio2

      pt = map_xy.call(ev.weathering.tas_sio2, ev.weathering.tas_alkalis)
      short = ev.crm.code.sub(/\A(?:USGS|NIST SRM)\s+/, "")
      {
        code: short,
        full_label: "#{ev.crm.code}: SiO₂ #{ev.weathering.tas_sio2}%, Alk #{ev.weathering.tas_alkalis}% → #{ev.weathering.tas_volcanic_name} (#{ev.weathering.tas_alkaline_series})",
        x: pt[:x],
        y: pt[:y]
      }
    end

    {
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
      points: points
    }
  end
end
