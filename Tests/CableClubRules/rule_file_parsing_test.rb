# Covers the .rules file format (CableClub.parse_rule_file/parse_rule_clause/
# load_rule_file, 002_CableClub.rb) against the real example files in
# OnlinePresets/.
require_relative "test_helper"
require "minitest/mock"

class RuleFileParsingTest < Minitest::Test
    def test_singles_rules_example
        name, desc, rules = CableClub.load_rule_file(File.join(REPO_ROOT, "OnlinePresets", "singles.rules"))

        assert_equal ["Restricted Singles", "Single battle w/ no legendaries @ Lv 70", 30, nil, 1, FixedLevelAdjustment],
                     [name, desc, rules.team_preview, rules.battle_mode, rules.rules_hash[:pokemon].length,
                      rules.levelAdjustment.class]
    end

    def test_doubles_rules_example
        name, _desc, rules = CableClub.load_rule_file(File.join(REPO_ROOT, "OnlinePresets", "doubles.rules"))

        assert_equal "Restricted Doubles", name
        assert_equal "double", rules.battle_mode
        assert_equal 1, rules.rules_hash[:team].length
    end

    def test_repeated_keys_accumulate_into_a_list
        Tempfile.create(["multi_rule", ".rules"]) do |f|
            f.write(<<~RULE)
                [Light Cup]
                Description = Max level 50, max weight 99kg, baby Pokemon only
                PartySize = 3,3
                PokemonRules = MaximumLevelRestriction,50
                PokemonRules = BannedSpeciesRestriction,MEWTWO,MEW
                PokemonRules = NoLegendaryRestriction
            RULE
            f.flush
            name, _desc, rules = CableClub.load_rule_file(f.path)

            assert_equal "Light Cup", name
            assert_equal 3, rules.rules_hash[:pokemon].length
        end
    end

    def test_parse_rule_clause_with_one_arg
        assert_equal ["FixedLevelAdjustment", [70]], CableClub.parse_rule_clause("FixedLevelAdjustment,70")
    end

    def test_parse_rule_clause_with_multiple_symbol_args
        assert_equal ["BannedSpeciesRestriction", [:MEWTWO, :MEW]], CableClub.parse_rule_clause("BannedSpeciesRestriction,MEWTWO,MEW")
    end

    def test_parse_rule_clause_with_no_args
        assert_equal ["NoLegendaryRestriction", []], CableClub.parse_rule_clause("NoLegendaryRestriction")
    end

    def test_party_size_is_read_as_min_and_max
        assert_equal [2, 4], CableClub.parse_party_size(" 2 , 4 ")
        assert_equal [0, 6], CableClub.parse_party_size("0,6")
    end

    def test_invalid_party_sizes_are_rejected
        ["3", "a,3", "-1,3", "5,3", "0,0", "1,7", "1,2,3", "٣,٣", ""].each do |party_size|
            assert_raises(CableClub::RuleFileError, party_size) { CableClub.parse_party_size(party_size) }
        end
    end

    def test_load_rule_file_reports_why_it_failed
        error = with_rule_file("[Cup]\nDescription = x\nPartySize = 3\n") do |path|
            assert_raises(CableClub::RuleFileError) { CableClub.load_rule_file(path) }
        end

        assert_includes error.message, "invalid PartySize \"3\""
    end

    def test_unescape_rule_text
        assert_equal "a\\b \"c\"", CableClub.unescape_rule_text("a\\\\b \\\"c\\\"")
        assert_equal "plain", CableClub.unescape_rule_text("plain")
    end

    def test_unknown_or_dangling_escapes_are_rejected
        ["a\\n", "a\\", "\\x"].each do |text|
            assert_raises(CableClub::RuleFileError, text) { CableClub.unescape_rule_text(text) }
        end
    end

    def test_escaped_quote_does_not_end_a_quoted_field
        assert_equal ["Foo", "\"a\\\",b\"", "C"], CableClub.split_rule_fields("Foo,\"a\\\",b\",C")
        assert_equal "a\",b", CableClub.infer_rule_arg("\"a\\\",b\"")
    end

    def test_unterminated_quote_is_rejected
        assert_raises(CableClub::RuleFileError) { CableClub.split_rule_fields("Foo,\"a,b") }
        assert_raises(CableClub::RuleFileError) { CableClub.split_rule_fields("Foo,\"a\\\"") }
    end

    def test_name_and_description_escapes_are_read
        name, desc, _rules = with_rule_file("[A \\\\ B]\nDescription = say \\\"hi\\\"\nPartySize = 1,6\n") do |path|
            CableClub.load_rule_file(path)
        end

        assert_equal ["A \\ B", "say \"hi\""], [name, desc]
    end

    def test_load_local_rules_skips_and_reports_bad_files
        Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                Dir.mkdir(CableClub::FOLDER_FOR_BATTLE_PRESETS)
                File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/good.rules", "[Good]\nDescription = x\nPartySize = 1,6\n")
                File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/bad.rules", "[Bad]\nDescription = x\nPartySize = 9,9\n")
                echoed = []
                errors = []
                rules = CableClub.stub(:echoln, ->(text) { echoed.push(text) }) { CableClub.load_local_rules(errors) }

                assert_equal [[["Good", "good.rules"]], ["bad.rules"]], [rules.map { |r| [r[0], r[3]] }, errors]
                assert_equal 1, echoed.length
                assert_match(/bad\.rules.*invalid PartySize/, echoed.first)
            end
        end
    end

    private

    def with_rule_file(text)
        Tempfile.create(["rule", ".rules"]) do |f|
            f.write(text)
            f.flush
            return yield(f.path)
        end
    end
end
