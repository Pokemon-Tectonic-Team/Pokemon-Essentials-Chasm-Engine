# Covers the .rules file writer (CableClub.format_rule_arg/format_rule_clause/
# write_rule_file_to_path, 002_CableClub.rb) - the inverse of the parsing
# covered by rule_file_parsing_test.rb.
require_relative "test_helper"

class RuleFileWritingTest < Minitest::Test
    def test_format_rule_arg_integer
        assert_equal "70", CableClub.format_rule_arg(70)
    end

    def test_format_rule_arg_booleans
        assert_equal "true", CableClub.format_rule_arg(true)
        assert_equal "false", CableClub.format_rule_arg(false)
    end

    def test_format_rule_arg_symbol
        assert_equal "MEWTWO", CableClub.format_rule_arg(:MEWTWO)
    end

    def test_format_rule_arg_string_gets_quoted
        assert_equal "\"some text\"", CableClub.format_rule_arg("some text")
    end

    def test_format_rule_arg_string_escapes_quotes_and_backslashes
        assert_equal "\"a\\\"b\\\\c\"", CableClub.format_rule_arg("a\"b\\c")
    end

    def test_string_arg_round_trips_through_a_clause
        value = "a\"b\\c,d"
        line = CableClub.format_rule_clause(NoLegendaryRestriction, value)

        assert_equal ["NoLegendaryRestriction", [value]], CableClub.parse_rule_clause(line)
    end

    def test_line_breaks_cannot_be_written
        ["a\nb", "a\rb"].each do |text|
            assert_raises(CableClub::RuleFileError, text.inspect) { CableClub.escape_rule_text(text) }
        end
    end

    def test_name_and_description_round_trip_with_backslashes_and_quotes
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 6)
        Tempfile.create(["escapes", ".rules"]) do |f|
            CableClub.write_rule_file_to_path(f.path, ["Cup \\ \"One\"", "C:\\ say \"hi\"", rules])
            name, desc, _reloaded = CableClub.load_rule_file(f.path)

            assert_equal ["Cup \\ \"One\"", "C:\\ say \"hi\""], [name, desc]
        end
    end

    def test_write_rule_file_creates_the_presets_folder_and_reuses_it
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 6)
        Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                CableClub.write_rule_file("a.rules", ["A", "desc", rules])
                CableClub.write_rule_file("b.rules", ["B", "desc", rules])

                assert_equal ["a.rules", "b.rules"], Dir.children(CableClub::FOLDER_FOR_BATTLE_PRESETS).sort
            end
        end
    end

    def test_unwritable_description_leaves_the_existing_file_untouched
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 6)
        Tempfile.create(["untouched", ".rules"]) do |f|
            f.write("original")
            f.flush
            assert_raises(CableClub::RuleFileError) do
                CableClub.write_rule_file_to_path(f.path, ["Cup", "two\nlines", rules])
            end
            assert_equal "original", File.read(f.path)
        end
    end

    def test_format_rule_clause_with_one_arg
        assert_equal "FixedLevelAdjustment,70", CableClub.format_rule_clause(FixedLevelAdjustment, 70)
    end

    def test_format_rule_clause_with_multiple_symbol_args
        assert_equal "BannedSpeciesRestriction,MEWTWO,MEW", CableClub.format_rule_clause(BannedSpeciesRestriction, :MEWTWO, :MEW)
    end

    def test_format_rule_clause_with_no_args
        assert_equal "NoLegendaryRestriction", CableClub.format_rule_clause(NoLegendaryRestriction)
    end

    # Round-trips a fully-populated PokemonOnlineRules through the real
    # writer and the real reader, so the writer is validated against the
    # already-tested parser rather than a hand-written expected string.
    def test_write_then_read_round_trip
        rules = PokemonOnlineRules.new
        rules.setTeamPreview(30)
        rules.setNumberRange(2, 4)
        rules.setBattleMode("double")
        rules.setLevelAdjustment(FixedLevelAdjustment, 70)
        rules.addPokemonRule(MinimumLevelRestriction, 10)
        rules.addPokemonRule(BannedSpeciesRestriction, :MEWTWO, :MEW)
        rules.addTeamRule(SpeciesClause)
        rules.addTeamRule(TotalLevelRestriction, 200)

        Tempfile.create(["roundtrip", ".rules"]) do |f|
            CableClub.write_rule_file_to_path(f.path, ["Round Trip Cup", "A round-trip test ruleset", rules])
            name, desc, reloaded = CableClub.load_rule_file(f.path)

            assert_equal ["Round Trip Cup", "A round-trip test ruleset", 30, 2, 4, "double", FixedLevelAdjustment, 2, 2],
                         [name, desc, reloaded.team_preview, reloaded.ruleset.minLength, reloaded.ruleset.maxLength,
                          reloaded.battle_mode, reloaded.levelAdjustment.class, reloaded.rules_hash[:pokemon].length,
                          reloaded.rules_hash[:team].length]
        end
    end

    def test_team_preview_omitted_when_zero
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 1)
        Tempfile.create(["no_preview", ".rules"]) do |f|
            CableClub.write_rule_file_to_path(f.path, ["No Preview", "desc", rules])

            refute_includes File.read(f.path), "TeamPreview"
        end
    end

    def test_level_adjustment_and_battle_mode_omitted_when_unset
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 1)
        Tempfile.create(["no_extras", ".rules"]) do |f|
            CableClub.write_rule_file_to_path(f.path, ["No Extras", "desc", rules])
            contents = File.read(f.path)

            refute_includes contents, "LevelAdjustment"
            refute_includes contents, "BattleMode"
        end
    end

    def test_multiple_pokemon_and_team_rules_each_get_their_own_line
        rules = PokemonOnlineRules.new
        rules.setNumberRange(1, 1)
        rules.addPokemonRule(NoLegendaryRestriction)
        rules.addPokemonRule(MaximumLevelRestriction, 50)
        rules.addTeamRule(ItemClause)
        Tempfile.create(["multi", ".rules"]) do |f|
            CableClub.write_rule_file_to_path(f.path, ["Multi", "desc", rules])
            _name, _desc, reloaded = CableClub.load_rule_file(f.path)

            assert_equal 2, reloaded.rules_hash[:pokemon].length
            assert_equal 1, reloaded.rules_hash[:team].length
        end
    end
end
