require "tempfile"
require "tmpdir"
require_relative "../../support/test_helper"

# The .rules files: reading them (against the examples in OnlinePresets/), writing them, and
# sending a ruleset between clients.
class CableClubTest < Minitest::Test
    PRESETS = File.expand_path("../../../OnlinePresets", __dir__)

    def test_the_singles_example_reads
        name, desc, rules = CableClub.load_rule_file(File.join(PRESETS, "singles.rules"))

        assert_equal ["Restricted Singles", "Single battle w/ no legendaries @ Lv 70", 30, nil, 1, FixedLevelAdjustment],
            [name, desc, rules.team_preview, rules.battle_mode, rules.rules_hash[:pokemon].length, rules.levelAdjustment.class]
    end

    def test_the_doubles_example_reads
        name, _desc, rules = CableClub.load_rule_file(File.join(PRESETS, "doubles.rules"))

        assert_equal ["Restricted Doubles", "double", 1], [name, rules.battle_mode, rules.rules_hash[:team].length]
    end

    def test_repeated_keys_accumulate_into_a_list
        text = <<~RULE
            [Light Cup]
            Description = Max level 50, max weight 99kg, baby Pokemon only
            PartySize = 3,3
            PokemonRules = MaximumLevelRestriction,50
            PokemonRules = BannedSpeciesRestriction,MEWTWO,MEW
            PokemonRules = NoLegendaryRestriction
        RULE
        name, _desc, rules = with_rule_file(text) { |path| CableClub.load_rule_file(path) }

        assert_equal ["Light Cup", 3], [name, rules.rules_hash[:pokemon].length]
    end

    def test_a_clause_with_one_arg_parses
        assert_equal ["FixedLevelAdjustment", [70]], CableClub.parse_rule_clause("FixedLevelAdjustment,70")
    end

    def test_a_clause_with_symbol_args_parses
        assert_equal ["BannedSpeciesRestriction", [:MEWTWO, :MEW]], CableClub.parse_rule_clause("BannedSpeciesRestriction,MEWTWO,MEW")
    end

    def test_a_clause_with_no_args_parses
        assert_equal ["NoLegendaryRestriction", []], CableClub.parse_rule_clause("NoLegendaryRestriction")
    end

    def test_party_size_is_read_as_min_and_max
        assert_equal([[2, 4], [0, 6]], [" 2 , 4 ", "0,6"].map { |value| CableClub.parse_party_size(value) })
    end

    def test_invalid_party_sizes_are_refused
        sizes = ["3", "a,3", "-1,3", "5,3", "0,0", "1,7", "1,2,3", "٣,٣", ""]

        assert_equal(sizes, sizes.select { |size| raises_rule_file_error? { CableClub.parse_party_size(size) } })
    end

    def test_a_refused_file_says_why
        error = with_rule_file("[Cup]\nDescription = x\nPartySize = 3\n") do |path|
            assert_raises(CableClub::RuleFileError) { CableClub.load_rule_file(path) }
        end

        assert_includes error.message, "invalid PartySize \"3\""
    end

    def test_escapes_are_read
        assert_equal(["a\\b \"c\"", "plain"], ["a\\\\b \\\"c\\\"", "plain"].map { |text| CableClub.unescape_rule_text(text) })
    end

    def test_unknown_or_dangling_escapes_are_refused
        texts = ["a\\n", "a\\", "\\x"]

        assert_equal(texts, texts.select { |text| raises_rule_file_error? { CableClub.unescape_rule_text(text) } })
    end

    def test_an_escaped_quote_does_not_end_a_quoted_field
        assert_equal [["Foo", "\"a\\\",b\"", "C"], "a\",b"],
            [CableClub.split_rule_fields("Foo,\"a\\\",b\",C"), CableClub.infer_rule_arg("\"a\\\",b\"")]
    end

    def test_an_unterminated_quote_is_refused
        fields = ["Foo,\"a,b", "Foo,\"a\\\""]

        assert_equal(fields, fields.select { |text| raises_rule_file_error? { CableClub.split_rule_fields(text) } })
    end

    def test_name_and_description_escapes_are_read
        name, desc, _rules = with_rule_file("[A \\\\ B]\nDescription = say \\\"hi\\\"\nPartySize = 1,6\n") do |path|
            CableClub.load_rule_file(path)
        end

        assert_equal ["A \\ B", "say \"hi\""], [name, desc]
    end

    def test_loading_local_rules_skips_and_reports_bad_files
        in_temp_folder do
            Dir.mkdir(CableClub::FOLDER_FOR_BATTLE_PRESETS)
            File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/good.rules", "[Good]\nDescription = x\nPartySize = 1,6\n")
            File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/bad.rules", "[Bad]\nDescription = x\nPartySize = 9,9\n")
            echoed = []
            errors = []
            rules = CableClub.stub(:echoln, ->(text) { echoed.push(text) }) { CableClub.load_local_rules(errors) }

            assert_equal [[["Good", "good.rules"]], ["bad.rules"]], [rules.map { |rule| [rule[0], rule[3]] }, errors]
            assert_equal 1, echoed.length
            assert_match(/bad\.rules.*invalid PartySize/, echoed.first)
        end
    end

    def test_args_are_written_by_type
        assert_equal(["70", "true", "false", "MEWTWO", "\"some text\""],
            [70, true, false, :MEWTWO, "some text"].map { |value| CableClub.format_rule_arg(value) })
    end

    def test_a_string_arg_escapes_quotes_and_backslashes
        assert_equal "\"a\\\"b\\\\c\"", CableClub.format_rule_arg("a\"b\\c")
    end

    def test_a_string_arg_round_trips_through_a_clause
        value = "a\"b\\c,d"
        line = CableClub.format_rule_clause(NoLegendaryRestriction, value)

        assert_equal ["NoLegendaryRestriction", [value]], CableClub.parse_rule_clause(line)
    end

    def test_line_breaks_cannot_be_written
        texts = ["a\nb", "a\rb"]

        assert_equal(texts, texts.select { |text| raises_rule_file_error? { CableClub.escape_rule_text(text) } })
    end

    def test_clauses_are_written_with_their_args
        assert_equal ["FixedLevelAdjustment,70", "BannedSpeciesRestriction,MEWTWO,MEW", "NoLegendaryRestriction"],
            [
                CableClub.format_rule_clause(FixedLevelAdjustment, 70),
                CableClub.format_rule_clause(BannedSpeciesRestriction, :MEWTWO, :MEW),
                CableClub.format_rule_clause(NoLegendaryRestriction),
            ]
    end

    def test_name_and_description_round_trip_with_backslashes_and_quotes
        name, desc, _rules = with_written_file(["Cup \\ \"One\"", "C:\\ say \"hi\"", rules_of(1, 6)]) do |path|
            CableClub.load_rule_file(path)
        end

        assert_equal ["Cup \\ \"One\"", "C:\\ say \"hi\""], [name, desc]
    end

    def test_writing_creates_the_presets_folder_and_reuses_it
        in_temp_folder do
            CableClub.write_rule_file("a.rules", ["A", "desc", rules_of(1, 6)])
            CableClub.write_rule_file("b.rules", ["B", "desc", rules_of(1, 6)])

            assert_equal ["a.rules", "b.rules"], Dir.children(CableClub::FOLDER_FOR_BATTLE_PRESETS).sort
        end
    end

    def test_an_unwritable_description_leaves_the_existing_file_untouched
        with_rule_file("original") do |path|
            assert_raises(CableClub::RuleFileError) { CableClub.write_rule_file_to_path(path, ["Cup", "two\nlines", rules_of(1, 6)]) }
            assert_equal "original", File.read(path)
        end
    end

    # Checks the writer against the reader rather than against a hand-written file.
    def test_a_full_ruleset_round_trips
        rules = rules_of(2, 4)
        rules.setTeamPreview(30)
        rules.setBattleMode("double")
        rules.setLevelAdjustment(FixedLevelAdjustment, 70)
        rules.addPokemonRule(MinimumLevelRestriction, 10)
        rules.addPokemonRule(BannedSpeciesRestriction, :MEWTWO, :MEW)
        rules.addTeamRule(SpeciesClause)
        rules.addTeamRule(TotalLevelRestriction, 200)
        name, desc, reloaded = with_written_file(["Round Trip Cup", "A round-trip test ruleset", rules]) { |path| CableClub.load_rule_file(path) }

        assert_equal ["Round Trip Cup", "A round-trip test ruleset", 30, 2, 4, "double", FixedLevelAdjustment, 2, 2],
            [name, desc, reloaded.team_preview, reloaded.ruleset.minLength, reloaded.ruleset.maxLength,
             reloaded.battle_mode, reloaded.levelAdjustment.class, reloaded.rules_hash[:pokemon].length, reloaded.rules_hash[:team].length]
    end

    def test_unset_preview_level_adjustment_and_battle_mode_are_left_out
        contents = with_written_file(["Plain", "desc", rules_of(1, 1)]) { |path| File.read(path) }

        assert_empty(%w[TeamPreview LevelAdjustment BattleMode].select { |key| contents.include?(key) })
    end

    def test_each_rule_gets_its_own_line
        rules = rules_of(1, 1)
        rules.addPokemonRule(NoLegendaryRestriction)
        rules.addPokemonRule(MaximumLevelRestriction, 50)
        rules.addTeamRule(ItemClause)
        _name, _desc, reloaded = with_written_file(["Multi", "desc", rules]) { |path| CableClub.load_rule_file(path) }

        assert_equal [2, 1], [reloaded.rules_hash[:pokemon].length, reloaded.rules_hash[:team].length]
    end

    def test_a_ruleset_round_trips_between_clients
        rules = PokemonOnlineRules.new
        rules.setBattleMode("double")
        rules.addPokemonRule(NoLegendaryRestriction)
        rules.setLevelAdjustment(FixedLevelAdjustment, 70)
        name, desc, sent = send_rule(["Test Ruleset", "A test ruleset", rules])

        assert_equal ["Test Ruleset", "A test ruleset", "double", FixedLevelAdjustment, 1],
            [name, desc, sent.battle_mode, sent.levelAdjustment.class, sent.rules_hash[:pokemon].length]
    end

    def test_a_ruleset_with_no_battle_mode_round_trips_between_clients
        _name, _desc, sent = send_rule(["Plain", "No special mode", PokemonOnlineRules.new])

        assert_nil sent.battle_mode
    end

    private

    def rules_of(min, max)
        rules = PokemonOnlineRules.new
        rules.setNumberRange(min, max)
        rules
    end

    def raises_rule_file_error?
        yield
        false
    rescue CableClub::RuleFileError
        true
    end

    def send_rule(battle_rule)
        writer = RecordWriter.new
        CableClub.write_battle_rule(writer, battle_rule)
        CableClub.parse_battle_rule(RecordParser.new(writer.line!.chomp))
    end

    def with_rule_file(text)
        Tempfile.create(["rule", ".rules"]) do |file|
            file.write(text)
            file.flush
            return yield(file.path)
        end
    end

    def with_written_file(battle_rule)
        Tempfile.create(["written", ".rules"]) do |file|
            CableClub.write_rule_file_to_path(file.path, battle_rule)
            return yield(file.path)
        end
    end

    def in_temp_folder(&)
        Dir.mktmpdir { |dir| Dir.chdir(dir, &) }
    end
end

# write_pkmn and parse_pkmn: a Pokémon on the wire, as the relay server passes it between clients.
class CableClubPokemonTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_ability(id: :ADAPTABILITY)
        create_item(id: :LEFTOVERS)
        create_move(id: :TACKLE, total_pp: 35)
        create_move(id: :GROWL, total_pp: 40)
        # Always female, so its gender is read without a gender ratio record.
        create_species(id: :EEVEE, abilities: [:RUNAWAY, :ADAPTABILITY], happiness: 0, gender_ratio: :AlwaysFemale,
            base_stats: { HP: 55, ATTACK: 55, DEFENSE: 50, SPECIAL_ATTACK: 45, SPECIAL_DEFENSE: 65, SPEED: 55 })
    end

    def eevee(name: +"Vee", owner_name: "Luna")
        pokemon = make_pokemon(:EEVEE, name: name, level: 25, item: :LEFTOVERS, moves: %i[TACKLE GROWL])
        pokemon.personalID = 0x1234
        pokemon.owner = Pokemon::Owner.new(555, owner_name, 1, 2)
        pokemon.shiny = false
        pokemon.ability_index = 1
        pokemon.add_first_move(:TACKLE)
        { HP: 1, ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 5, SPEED: 6 }.each { |stat, value| pokemon.ev[stat] = value }
        pokemon.cool = 3
        pokemon
    end

    def wire_line(pokemon)
        writer = RecordWriter.new
        CableClub.write_pkmn(writer, pokemon)
        writer.line!.chomp
    end

    def sent_and_parsed(pokemon) = CableClub.parse_pkmn(RecordParser.new(wire_line(pokemon)))

    # The wire format, field by field. The relay server reads the same fields in this order.
    def test_a_pokemon_is_written_in_the_wire_order
        pokemon = eevee
        expected = [
            "EEVEE", "25", "4660",            # species, level, personalID
            "555", "Luna", "1",               # owner id, name, gender
            pokemon.exp.to_s, "0",            # exp, form
            "LEFTOVERS", "", "NORMAL",        # both item slots, itemTypeChosen
            "2", "TACKLE", "GROWL",           # moves: count, then ids
            "1", "TACKLE",                    # first moves: count, then ids
            "1", "false", "ADAPTABILITY", "1", # gender, shiny, ability, ability index
            pokemon.nature_id.to_s, "",       # nature, nature for stats
            "1", "2", "3", "4", "5", "6",     # style values
            "0", "Vee", "POKEBALL", "0",      # happiness, name, ball, steps to hatch
            "0", "0", "", "25", "0",          # obtain method, map, text, level, hatched map
            "3", "0", "0", "0", "0", "0",     # contest stats
            "0",                              # ribbons: count
            "false",                          # fused
        ]

        assert_equal expected, wire_line(pokemon).split(",", -1)
    end

    # Writing what was parsed gives the same line, so a parse loses nothing the wire carries.
    def test_a_parsed_pokemon_writes_the_same_line
        line = wire_line(eevee)

        assert_equal line, wire_line(CableClub.parse_pkmn(RecordParser.new(line)))
    end

    def test_a_parsed_pokemon_keeps_its_identity
        parsed = sent_and_parsed(eevee)

        assert_attributes({ species: :EEVEE, level: 25, personalID: 0x1234, name: "Vee", items: [:LEFTOVERS],
                            ability_id: :ADAPTABILITY, first_moves: [:TACKLE], cool: 3, shiny?: false, }, parsed)
    end

    def test_a_parsed_pokemon_keeps_its_owner
        owner = sent_and_parsed(eevee).owner

        assert_attributes({ id: 555, name: "Luna", gender: 1 }, owner)
    end

    def test_a_parsed_pokemon_keeps_its_moves
        assert_equal %i[TACKLE GROWL], sent_and_parsed(eevee).moves.map(&:id)
    end

    # Current PP isn't sent, so each move arrives with full PP.
    def test_a_parsed_pokemon_has_full_pp
        pokemon = eevee
        pokemon.moves[1].pp = 2

        assert_equal([[35, 35], [40, 40]], sent_and_parsed(pokemon).moves.map { |move| [move.pp, move.total_pp] })
    end

    # HP isn't sent. Pokemon.new starts at full HP, and calc_stats keeps the missing HP, none.
    def test_a_parsed_pokemon_has_full_hp
        pokemon = eevee
        pokemon.hp = 10
        parsed = sent_and_parsed(pokemon)

        assert_equal parsed.totalhp, parsed.hp
    end

    # parse_pkmn runs calc_stats last, so the stats follow the style values sent.
    def test_a_parsed_pokemons_stats_follow_its_style_values
        pokemon = eevee
        pokemon.calc_stats
        parsed = sent_and_parsed(pokemon)

        assert_equal [pokemon.totalhp, pokemon.attack, pokemon.speed], [parsed.totalhp, parsed.attack, parsed.speed]
    end

    def test_a_parsed_pokemon_keeps_its_style_values
        parsed = sent_and_parsed(eevee)

        assert_equal({ HP: 1, ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 5, SPEED: 6 }, parsed.ev)
    end

    # A name holding a comma or backslash would break the line, so a stand-in is sent.
    def test_unsafe_names_are_sent_as_stand_ins
        parsed = sent_and_parsed(eevee(name: +"V,ee", owner_name: "Lu\\na"))

        assert_equal ["Eevee", "Val"], [parsed.name, parsed.owner.name]
    end

    # The ability sent is dropped for the one its index gives.
    def test_a_parsed_pokemons_ability_follows_its_index
        pokemon = eevee
        pokemon.ability = :RUNAWAY

        assert_equal :ADAPTABILITY, sent_and_parsed(pokemon).ability_id
    end

    # The species name is sent for a Pokémon with no nickname, and arrives as no nickname.
    def test_a_pokemon_with_no_nickname_arrives_with_none
        refute_predicate sent_and_parsed(eevee(name: nil)), :nicknamed?
    end

    def test_a_fused_pokemons_stats_are_worked_out
        pokemon = eevee
        pokemon.fused = eevee(name: +"Fuse")
        pokemon.fused.calc_stats

        assert_equal pokemon.fused.attack, sent_and_parsed(pokemon).fused.attack
    end

    def test_a_fused_pokemon_is_sent_with_its_fusion
        pokemon = eevee
        pokemon.fused = eevee(name: +"Fuse")

        assert_equal "Fuse", sent_and_parsed(pokemon).fused.name
    end

    def test_a_party_is_sent_as_a_count_and_each_pokemon
        writer = RecordWriter.new
        writer.int(2)
        [eevee(name: +"One"), eevee(name: +"Two")].each { |pokemon| CableClub.write_pkmn(writer, pokemon) }
        party = CableClub.parse_party(RecordParser.new(writer.line!.chomp))

        assert_equal %w[One Two], party.map(&:name)
    end
end
