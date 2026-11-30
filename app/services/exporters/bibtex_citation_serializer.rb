# frozen_string_literal: true

module Exporters
  # Generates valid UTF-8 BibTeX (.bib) bibliographies citing the primary geological
  # maps, soil surveys, geochemical reference databases, analytical/petrological
  # methodology papers, and individual matched specimen DOIs/IGSNs used by DCI Tailor.
  class BibtexCitationSerializer
    CORE_ENTRIES = [
      <<~BIB.strip,
        @article{peters2018macrostrat,
          author  = {Peters, Shanan E. and Husson, Jon M. and Czaplewski, John},
          title   = {{Macrostrat}: A Platform for Geological Data Integration and Deep-Time {Earth} Crust Research},
          journal = {Geochemistry, Geophysics, Geosystems},
          year    = {2018},
          volume  = {19},
          number  = {4},
          pages   = {1393--1409},
          doi     = {10.1029/2018GC007467}
        }
      BIB
      <<~BIB.strip,
        @techreport{smith2013usgs_ds801,
          author      = {Smith, David B. and Cannon, William F. and Woodruff, Laurel G. and Solano, Federico and Kilburn, James E. and Fey, David L.},
          title       = {Geochemical and Mineralogical Data for Soils of the Conterminous {United States}},
          institution = {U.S. Geological Survey},
          type        = {Data Series},
          number      = {801},
          year        = {2013},
          doi         = {10.3133/ds801}
        }
      BIB
      <<~BIB.strip,
        @article{nesbitt1982cia,
          author  = {Nesbitt, H. W. and Young, G. M.},
          title   = {Early {Proterozoic} Climates and Plate Motions Inferred from Major Element Chemistry of Lutites},
          journal = {Nature},
          year    = {1982},
          volume  = {299},
          pages   = {715--717},
          doi     = {10.1038/299715a0}
        }
      BIB
      <<~BIB.strip,
        @article{mclennan1993weathering,
          author  = {McLennan, Scott M.},
          title   = {Weathering and Global Denudation},
          journal = {The Journal of Geology},
          year    = {1993},
          volume  = {101},
          number  = {2},
          pages   = {295--303},
          doi     = {10.1086/648222}
        }
      BIB
      <<~BIB.strip,
        @article{fedo1995unraveling,
          author  = {Fedo, Christopher M. and Nesbitt, H. Wayne and Young, Grant M.},
          title   = {Unraveling the Effects of Potassium Metasomatism in Sedimentary Rocks and Paleosols, with Implications for Paleoweathering Conditions and Provenance},
          journal = {Geology},
          year    = {1995},
          volume  = {23},
          number  = {10},
          pages   = {921--924},
          doi     = {10.1130/0091-7613(1995)023<0921:UTEOPM>2.3.CO;2}
        }
      BIB
      <<~BIB.strip,
        @article{cox1995influence,
          author  = {Cox, Randal and Lowe, Donald R. and Cullers, Robert L.},
          title   = {The Influence of Sediment Recycling and Basement Composition on Evolution of Mudrock Chemistry in the Southwestern {United States}},
          journal = {Geochimica et Cosmochimica Acta},
          year    = {1995},
          volume  = {59},
          number  = {14},
          pages   = {2919--2940},
          doi     = {10.1016/0016-7037(95)00185-9}
        }
      BIB
      <<~BIB.strip,
        @article{parker1970index,
          author  = {Parker, Andrew},
          title   = {An Index of Weathering for Silicate Rocks},
          journal = {Geological Magazine},
          year    = {1970},
          volume  = {107},
          number  = {6},
          pages   = {501--504},
          doi     = {10.1017/S0016756800058581}
        }
      BIB
      <<~BIB.strip,
        @article{middlemost1994naming,
          author  = {Middlemost, Eric A. K.},
          title   = {Naming Materials in the Magma/Igneous Rock System},
          journal = {Earth-Science Reviews},
          year    = {1994},
          volume  = {37},
          number  = {3--4},
          pages   = {215--224},
          doi     = {10.1016/0012-8252(94)90029-9}
        }
      BIB
      <<~BIB.strip,
        @article{winkler1954bedeutung,
          author  = {Winkler, Helmut G. F.},
          title   = {{B}edeutung der {K}orngr{\\"o}ssenverteilung und des {M}ineralbestandes von {T}onen f{\\"u}r die {H}erstellung grobkeramischer {E}rzeugnisse},
          journal = {Berichte der Deutschen Keramischen Gesellschaft},
          year    = {1954},
          volume  = {31},
          pages   = {337--343}
        }
      BIB
      <<~BIB.strip,
        @article{jochum2016georem,
          author  = {Jochum, Klaus Peter and Weis, Ulrike and Schwager, B{\\"a}rbel and Stoll, Brigitte and Wilson, Stephen A. and Haug, Gerald H. and Andreae, Meinrat O. and Enzweiler, Jacinta},
          title   = {Reference Values Following {ISO} Guidelines for Frequently Requested Rock Reference Materials},
          journal = {Geostandards and Geoanalytical Research},
          year    = {2016},
          volume  = {40},
          number  = {3},
          pages   = {333--350},
          doi     = {10.1111/ggr.12094}
        }
      BIB
      <<~BIB.strip,
        @article{lebas1986tas,
          author  = {Le Bas, M. J. and Le Maitre, R. W. and Streckeisen, A. and Zanettin, B.},
          title   = {A Chemical Classification of Volcanic Rocks Based on the Total Alkali--Silica Diagram},
          journal = {Journal of Petrology},
          year    = {1986},
          volume  = {27},
          number  = {3},
          pages   = {745--750},
          doi     = {10.1093/petrology/27.3.745}
        }
      BIB
      <<~BIB.strip,
        @article{irvine1971chemical,
          author  = {Irvine, T. N. and Baragar, W. R. A.},
          title   = {A Guide to the Chemical Classification of the Common Volcanic Rocks},
          journal = {Canadian Journal of Earth Sciences},
          year    = {1971},
          volume  = {8},
          number  = {5},
          pages   = {523--548},
          doi     = {10.1139/e71-055}
        }
      BIB
      <<~BIB.strip,
        @book{aitchison1986coda,
          author    = {Aitchison, John},
          title     = {The Statistical Analysis of Compositional Data},
          publisher = {Chapman and Hall},
          address   = {London},
          year      = {1986}
        }
      BIB
      <<~BIB.strip,
        @article{martinferndez2003zeros,
          author  = {Mart{\\'i}n-Fern{\\'a}ndez, J. A. and Barcel{\\'o}-Vidal, C. and Pawlowsky-Glahn, V.},
          title   = {Dealing with Zeros and Missing Values in Compositional Data Sets Using Nonparametric Imputation},
          journal = {Mathematical Geology},
          year    = {2003},
          volume  = {35},
          number  = {3},
          pages   = {253--278},
          doi     = {10.1023/A:1023866030544}
        }
      BIB
      <<~BIB.strip,
        @article{herrmann2002minsq,
          author  = {Herrmann, Walter and Berry, Ron F.},
          title   = {{MINSQ} --- A Least Squares Spreadsheet Method for Calculating Mineral Proportions from Whole Rock Major Element Analyses},
          journal = {Geochemistry: Exploration, Environment, Analysis},
          year    = {2002},
          volume  = {2},
          number  = {4},
          pages   = {361--368},
          doi     = {10.1144/1467-787302-010}
        }
      BIB
      <<~BIB.strip,
        @article{giordano2008viscosity,
          author  = {Giordano, Daniele and Russell, James K. and Dingwell, Donald B.},
          title   = {Viscosity of Magmatic Liquids: A Model},
          journal = {Earth and Planetary Science Letters},
          year    = {2008},
          volume  = {271},
          number  = {1--4},
          pages   = {123--134},
          doi     = {10.1016/j.epsl.2008.03.038}
        }
      BIB
      <<~BIB.strip,
        @article{angell1995formation,
          author  = {Angell, C. Austen},
          title   = {Formation of Glasses from Liquids and Biopolymers},
          journal = {Science},
          year    = {1995},
          volume  = {267},
          number  = {5206},
          pages   = {1924--1935},
          doi     = {10.1126/science.267.5206.1924}
        }
      BIB
      <<~BIB.strip,
        @book{mysen1988silicate,
          author    = {Mysen, Bj{\\o}rn O.},
          title     = {Structure and Properties of Silicate Melts},
          publisher = {Elsevier},
          address   = {Amsterdam},
          year      = {1988}
        }
      BIB
      <<~BIB.strip,
        @article{duffy1976optical,
          author  = {Duffy, J. A. and Ingram, M. D.},
          title   = {An Interpretation of Glass Chemistry in Terms of the Optical Basicity Concept},
          journal = {Journal of Non-Crystalline Solids},
          year    = {1976},
          volume  = {21},
          number  = {3},
          pages   = {373--410},
          doi     = {10.1016/0022-3093(76)90027-2}
        }
      BIB
      <<~BIB.strip,
        @article{stull1912porcelain,
          author  = {Stull, Ray T.},
          title   = {Influences of Variable Silica and Alumina on Porcelain Glazes of Constant {RO}},
          journal = {Transactions of the American Ceramic Society},
          year    = {1912},
          volume  = {14},
          pages   = {62--70}
        }
      BIB
      <<~BIB.strip,
        @book{rollinson1993geochemical,
          author    = {Rollinson, Hugh R.},
          title     = {Using Geochemical Data: Evaluation, Presentation, Interpretation},
          publisher = {Longman Scientific \\& Technical},
          year      = {1993}
        }
      BIB
      <<~BIB.strip,
        @book{cross1902cipw,
          author    = {Cross, Whitman and Iddings, Joseph P. and Pirsson, Louis V. and Washington, Henry S.},
          title     = {Quantitative Classification of Igneous Rocks},
          publisher = {University of Chicago Press},
          year      = {1902}
        }
      BIB
      <<~BIB.strip,
        @article{middlemost1989iron,
          author  = {Middlemost, Eric A. K.},
          title   = {Iron Oxidation Ratios, Norms and the Classification of Volcanic Rocks},
          journal = {Chemical Geology},
          year    = {1989},
          volume  = {77},
          number  = {1},
          pages   = {19--26},
          doi     = {10.1016/0009-2541(89)90011-9}
        }
      BIB
      <<~BIB.strip,
        @book{kish1965survey,
          author    = {Kish, Leslie},
          title     = {Survey Sampling},
          publisher = {John Wiley \\& Sons},
          address   = {New York},
          year      = {1965}
        }
      BIB
      <<~BIB.strip,
        @article{dell1983borosilicate,
          author  = {Dell, W. J. and Bray, P. J. and Xiao, S. Z.},
          title   = {$\\mathrm{^{11}B}$ {NMR} Studies and Structural Modeling of $\\mathrm{Na_2O}$--$\\mathrm{B_2O_3}$--$\\mathrm{SiO_2}$ Glasses of High Soda Content},
          journal = {Journal of Non-Crystalline Solids},
          year    = {1983},
          volume  = {58},
          number  = {1},
          pages   = {1--16},
          doi     = {10.1016/0022-3093(83)90097-2}
        }
      BIB
      <<~BIB.strip,
        @article{lechler1987loi,
          author  = {Lechler, Paul J. and Desilets, Mario O.},
          title   = {A Review of the Use of Loss on Ignition as a Measurement of Total Volatiles in Whole-Rock Analysis},
          journal = {Chemical Geology},
          year    = {1987},
          volume  = {63},
          number  = {3--4},
          pages   = {341--344},
          doi     = {10.1016/0009-2541(87)90171-9}
        }
      BIB
      <<~BIB.strip,
        @article{english1927coe,
          author  = {English, S. and Turner, W. E. S.},
          title   = {Relationship Between Chemical Composition and the Thermal Expansion of Glasses},
          journal = {Journal of the American Ceramic Society},
          year    = {1927},
          volume  = {10},
          number  = {8},
          pages   = {551--560},
          doi     = {10.1111/j.1151-2916.1927.tb16425.x}
        }
      BIB
      <<~BIB.strip
        @article{ito2017clay,
          author  = {Ito, Akihiko and Wagai, Rota},
          title   = {Global Distribution of Clay-Size Minerals on Land Surface for Biogeochemical and Climatological Studies},
          journal = {Scientific Data},
          year    = {2017},
          volume  = {4},
          pages   = {170103},
          doi     = {10.1038/sdata.2017.103}
        }
      BIB
    ].freeze

    def self.core_methodology_bibtex
      CORE_ENTRIES.join("\n\n") + "\n"
    end

    def self.call(sample_or_assay)
      new(sample_or_assay).call
    end

    def initialize(sample_or_assay)
      if sample_or_assay.is_a?(AssayResult)
        @assay_result = sample_or_assay
        @sample = sample_or_assay.user_sample
      else
        @sample = sample_or_assay
        @assay_result = sample_or_assay&.latest_assay_result
      end

      raise ArgumentError, "UserSample is required" if @sample.nil?
      raise ArgumentError, "AssayResult is required" if @assay_result.nil?
    end

    def call
      entries = []
      entries << build_sample_entry
      entries << build_crm_entry
      entries << build_world_benchmark_entry
      entries << build_geologic_unit_entry if @sample.geologic_unit.present?
      entries << build_soil_entry if @sample.soil_profile.present?
      entries.concat(build_matched_specimen_entries)
      entries.concat(CORE_ENTRIES)
      entries.compact.uniq.join("\n\n") + "\n"
    end

    private

    BIB_ESCAPE_MAP = {
      "\\" => "\\textbackslash{}",
      "&"  => "\\&",
      "%"  => "\\%",
      "$"  => "\\$",
      "#"  => "\\#",
      "_"  => "\\_",
      "{"  => "\\{",
      "}"  => "\\}",
      "~"  => "\\textasciitilde{}",
      "^"  => "\\textasciicircum{}"
    }.freeze

    def build_world_benchmark_entry
      return nil unless defined?(Chemistry::WorldCeramicBenchmarks)

      prov = @assay_result.spatial_provenance.is_a?(Hash) ? @assay_result.spatial_provenance : {}
      wb_key = prov["world_benchmark_key"].presence || @assay_result.lab_report_ref.to_s.downcase
      bm = Chemistry::WorldCeramicBenchmarks.find(wb_key)
      return nil unless bm

      yr = bm.citation.to_s[/\b(19\d{2}|20\d{2})\b/, 1] || "2026"
      <<~BIB.strip
        @techreport{world_benchmark_#{bm.key},
          title        = {{#{escape_bib(bm.citation)}: #{escape_bib(bm.name)} (#{escape_bib(bm.region)}, #{escape_bib(bm.country)})}},
          institution  = {#{escape_bib(bm.survey_agency)}},
          year         = {#{yr}},
          howpublished = {\\url{#{sanitize_bib_url(bm.survey_url)}}}
        }
      BIB
    end

    def build_crm_entry
      prov = @assay_result.spatial_provenance.is_a?(Hash) ? @assay_result.spatial_provenance : {}
      crm_key = prov["crm_key"].presence || @assay_result.lab_report_ref.to_s.downcase.gsub(/[^a-z0-9]+/, "_")
      crm = Chemistry::CertifiedReferenceMaterials.find(crm_key)
      return nil unless crm

      yr = crm.citation.to_s[/\b(19\d{2}|20\d{2})\b/, 1] || "2016"
      <<~BIB.strip
        @techreport{crm_#{crm.key},
          title        = {{#{escape_bib(crm.citation)}: #{escape_bib(crm.code)} (#{escape_bib(crm.name)})}},
          institution  = {#{escape_bib(crm.agency)}},
          year         = {#{yr}},
          howpublished = {\\url{#{sanitize_bib_url(crm.doi_or_url)}}}
        }
      BIB
    end

    def build_sample_entry
      coords = if @sample.latitude.present? && @sample.longitude.present?
        format("%.5f, %.5f", @sample.latitude, @sample.longitude)
      else
        "unlocated"
      end
      <<~BIB.strip
        @misc{dci_tailor_sample_#{@sample.id},
          title        = {{#{escape_bib(@sample.title)} (DCI Tailor Geochemical \\& Ceramic Assay Record \\##{@sample.id})}},
          author       = {{Detective Ceramic Ingredient Tailor}},
          year         = {#{(@assay_result.updated_at || Time.current).utc.year}},
          note         = {Category: #{escape_bib(@sample.material_category)}; WGS84: #{coords}; Source: #{escape_bib(@assay_result.source_type)}}
        }
      BIB
    end

    def build_geologic_unit_entry
      unit = @sample.geologic_unit
      meta = unit.lithology.is_a?(Hash) ? unit.lithology : {}
      age_note = (unit.chronostratigraphic_age_bounds.presence || unit.age.presence)
      age_suffix = age_note ? " (#{escape_bib(age_note)})" : ""

      if meta["provider_code"].present?
        provider_label = meta["provider_label"].presence || meta["provider_code"].to_s.upcase
        ref_source = meta["ref_source"].presence || provider_label
        bib_key = "geologic_unit_#{meta['provider_code'].to_s.gsub(/[^A-Za-z0-9]/, '_')}_#{unit.macrostrat_id}"
        <<~BIB.strip
          @misc{#{bib_key},
            title        = {{#{escape_bib(provider_label)} Geologic Map Unit: #{escape_bib(unit.name || unit.strat_name || 'Mapped Unit')}#{age_suffix}}},
            author       = {{#{escape_bib(ref_source)}}},
            year         = {2026},
            howpublished = {\\url{#{sanitize_bib_url(unit.macrostrat_sift_url)}}},
            note         = {Scale: #{escape_bib(unit.map_scale || 'unspecified')}}
          }
        BIB
      else
        ref_note = unit.primary_reference_summary.present? ? "; Primary survey: #{escape_bib(unit.primary_reference_summary)}" : ""
        <<~BIB.strip
          @misc{macrostrat_unit_#{unit.macrostrat_id},
            title        = {{Macrostrat Geologic Map Unit \\##{unit.macrostrat_id}: #{escape_bib(unit.name || unit.strat_name || 'Mapped Unit')}#{age_suffix}}},
            author       = {{Macrostrat}},
            year         = {2026},
            howpublished = {\\url{#{sanitize_bib_url(unit.macrostrat_sift_url)}}},
            note         = {Scale: #{escape_bib(unit.map_scale || 'unspecified')}#{ref_note}}
          }
        BIB
      end
    end

    def build_soil_entry
      soil = @sample.soil_profile
      if soil.source.to_s == "isric_soilgrids"
        <<~BIB.strip
          @article{poggio2021soilgrids,
            author  = {Poggio, Laura and de Sousa, Luis M. and Batjes, Niels H. and Heuvelink, Gerard B. M. and Kempen, Bas and Ribeiro, Eloi and Rossiter, David},
            title   = {{SoilGrids} 2.0: Producing Soil Information for the Globe with Quantified Spatial Uncertainty},
            journal = {SOIL},
            year    = {2021},
            volume  = {7},
            pages   = {217--240},
            doi     = {10.5194/soil-7-217-2021}
          }
        BIB
      else
        <<~BIB.strip
          @misc{usda_nrcs_ssurgo_#{soil.mukey.to_s.gsub(/[^A-Za-z0-9]/, '_')},
            author       = {{Soil Survey Staff, Natural Resources Conservation Service, USDA}},
            title        = {{Soil Survey Geographic (SSURGO) Database --- Map Unit #{escape_bib(soil.mukey)}: #{escape_bib(soil.summary_label)}}},
            year         = {2026},
            howpublished = {\\url{https://sdmdataaccess.sc.egov.usda.gov}}
          }
        BIB
      end
    end

    def build_matched_specimen_entries
      refs = [ @assay_result.reference_assay, *@assay_result.matched_reference_assays(limit: 30) ].compact.uniq(&:id)
      seen_keys = {}

      refs.filter_map do |ref|
        next if ref.doi == "10.3133/ds801" && ref.igsn.blank?

        if ref.doi.present?
          key = "specimen_doi_#{ref.doi.gsub(/[^A-Za-z0-9]/, '_').downcase}"
          next if seen_keys[key]
          seen_keys[key] = true
          yr = ref.citation_text.to_s[/\b(19\d{2}|20\d{2})\b/, 1] || "2026"

          <<~BIB.strip
            @misc{#{key},
              title        = {{#{escape_bib(ref.citation_text || ref.display_title)}}},
              author       = {{#{escape_bib(ref.source.to_s.upcase)}}},
              year         = {#{yr}},
              doi          = {#{sanitize_bib_raw(ref.doi)}},
              note         = {Specimen: #{escape_bib(ref.display_title)}#{ref.igsn && !ref.fuzzed_coordinates? ? " (IGSN: #{escape_bib(ref.igsn)})" : ''}}
            }
          BIB
        elsif ref.igsn.present? && !ref.fuzzed_coordinates?
          key = "specimen_igsn_#{ref.igsn.gsub(/[^A-Za-z0-9]/, '_').downcase}"
          next if seen_keys[key]
          seen_keys[key] = true
          yr = ref.citation_text.to_s[/\b(19\d{2}|20\d{2})\b/, 1] || "2026"

          <<~BIB.strip
            @misc{#{key},
              title        = {{SESAR / IGSN Specimen #{escape_bib(ref.igsn)}: #{escape_bib(ref.display_title)}}},
              author       = {{#{escape_bib(ref.source.to_s.upcase)}}},
              year         = {#{yr}},
              howpublished = {\\url{#{sanitize_bib_url(ref.igsn_url)}}}
            }
          BIB
        end
      end
    end

    def sanitize_bib_raw(text)
      text.to_s.strip.gsub(/[{}]/, "")
    end

    def sanitize_bib_url(text)
      text.to_s.strip.gsub(/[{}]/, "").gsub("#", "\\#").gsub("%", "\\%")
    end

    def escape_bib(text)
      text.to_s.gsub(/[\\&%$#_{}~^]/, BIB_ESCAPE_MAP)
    end
  end
end
