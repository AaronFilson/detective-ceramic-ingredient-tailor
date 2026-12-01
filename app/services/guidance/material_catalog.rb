# frozen_string_literal: true

module Guidance
  # Canonical choices for the two application starting points:
  #   1) "I dug up [material] in my garden, is this good for [use]?"
  #   2) "I want to find [target], what is in my area?"
  class MaterialCatalog
    DUG_UP_MATERIALS = [
      { key: "clay", label: "clay / sticky subsoil", short_label: "Clay" },
      { key: "rock", label: "rocks / stones / gravel", short_label: "Rocks" },
      { key: "sand_silt", label: "sand / creek silt", short_label: "Sand / Silt" },
      { key: "soil", label: "garden soil / dirt", short_label: "Garden Soil" },
      { key: "wood_ash", label: "wood ash / fireplace ash", short_label: "Wood Ash" },
      { key: "other", label: "something else / unsure", short_label: "Other" }
    ].map(&:freeze).freeze

    DUG_UP_USES = [
      { key: "pottery", label: "pottery (clay body / handbuilding / wheel)", short_label: "Pottery" },
      { key: "glaze", label: "making a glaze", short_label: "Glaze" },
      { key: "slip", label: "slip / engobe / surface decoration", short_label: "Slip / Engobe" },
      { key: "grog", label: "grog / temper / surface speckle", short_label: "Grog / Temper" },
      { key: "unsure", label: "not sure yet — help me evaluate it", short_label: "Evaluate" }
    ].map(&:freeze).freeze

    FIND_TARGETS = [
      {
        key: "clay_for_pottery",
        label: "clay for pottery",
        short_label: "Clay for Pottery",
        material: "clay",
        use: "pottery",
        include_soil: true,
        summary: "Plastic sedimentary, alluvial, or residual clays suited for testing as a clay body."
      },
      {
        key: "clay_for_slip",
        label: "clay for slip or engobe",
        short_label: "Clay for Slip",
        material: "clay",
        use: "slip",
        include_soil: true,
        summary: "Fine iron-bearing or light-firing clays for decorative slips and terra sigillata."
      },
      {
        key: "rock_for_glaze",
        label: "rocks to make glaze",
        short_label: "Rocks for Glaze",
        material: "rock",
        use: "glaze",
        include_soil: false,
        summary: "Igneous, metamorphic, or carbonate rocks that melt or flux at stoneware temperatures."
      },
      {
        key: "feldspar_flux",
        label: "feldspar or fluxing rocks (granite, basalt, volcanic ash)",
        short_label: "Feldspar & Flux Rocks",
        material: "rock",
        use: "glaze",
        include_soil: false,
        summary: "Alkali- or iron/calcium-rich igneous rocks, pegmatite spars, and tephra."
      },
      {
        key: "silica_grog",
        label: "quartz / silica sand / grog",
        short_label: "Quartz & Silica",
        material: "sand_silt",
        use: "grog",
        include_soil: false,
        summary: "Clean quartz sand, quartzite, or refractory aggregate for silica and body opening."
      },
      {
        key: "colorant_ochre",
        label: "iron-rich ochre / pigment stones",
        short_label: "Iron Ochre & Pigments",
        material: "rock",
        use: "slip",
        include_soil: true,
        summary: "Oxidized iron-rich earths and gossan stains used in small percentages."
      },
      {
        key: "other",
        label: "any ceramic raw materials",
        short_label: "General Raw Materials",
        material: "other",
        use: "unsure",
        include_soil: true,
        summary: "Broad geological and historical mineral overview for your area."
      }
    ].map(&:freeze).freeze

    DUG_UP_MATERIAL_MAP = DUG_UP_MATERIALS.index_by { |item| item[:key] }.freeze
    DUG_UP_USE_MAP = DUG_UP_USES.index_by { |item| item[:key] }.freeze
    FIND_TARGET_MAP = FIND_TARGETS.index_by { |item| item[:key] }.freeze

    def self.normalize_dug_up_material(raw)
      key = raw.to_s.strip.downcase
      DUG_UP_MATERIAL_MAP.key?(key) ? key : "clay"
    end

    def self.normalize_dug_up_use(raw)
      key = raw.to_s.strip.downcase
      DUG_UP_USE_MAP.key?(key) ? key : "pottery"
    end

    def self.normalize_find_target(raw)
      key = raw.to_s.strip.downcase
      FIND_TARGET_MAP.key?(key) ? key : "clay_for_pottery"
    end

    def self.dug_up_material_info(key)
      DUG_UP_MATERIAL_MAP.fetch(normalize_dug_up_material(key))
    end

    def self.dug_up_use_info(key)
      DUG_UP_USE_MAP.fetch(normalize_dug_up_use(key))
    end

    def self.find_target_info(key)
      FIND_TARGET_MAP.fetch(normalize_find_target(key))
    end
  end
end
