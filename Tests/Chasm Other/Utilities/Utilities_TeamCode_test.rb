require "tmpdir"
require_relative "../../support/test_helper"

class UtilitiesTeamCodeTest < Minitest::Test
    GameTemp = Struct.new(:in_battle)

    def setup
        create_item(id: :SHINYCHARM)
        create_item(id: :LEFTOVERS)
        create_item(id: :CHARCOAL)
        create_item(id: :PRISM, flags: ["TypeSetting"])
        create_type(id: :NORMAL)
        create_type(id: :FIRE)
        create_move(id: :EMBER, total_pp: 25)
        create_move(id: :SCRATCH, total_pp: 35)
        create_move(id: :SURF, total_pp: 15)
        create_ability(id: :BLAZE)
        create_ability(id: :SOLARPOWER, flags: ["MultipleItems"])
        create_ability(id: :LEVITATE)
        # No happiness, so decode_team rolls no traits, likes or dislikes.
        create_species(id: :CHARMANDER, abilities: [:BLAZE, :SOLARPOWER], happiness: 0,
            moves: [[1, :SCRATCH]], tutor_moves: [:EMBER])
        create_species(id: :CHARMANDER_1, species: :CHARMANDER, form: 1, abilities: [:BLAZE], happiness: 0)
        without_form_moves(:CHARMANDER)
        $PokemonBag = PokemonBag.new
        $game_temp = GameTemp.new(false)
        @logged = []
    end

    def teardown
        $PokemonBag = nil
        $game_temp = nil
    end

    # decode_team reports through echoln, which runs with the test as self.
    def run(...)
        stub(:echoln, ->(message) { @logged << message }) { super }
    end

    def test_legal_ability_sets_its_index
        mon = decode_team(team_code(ability: "SOLARPOWER")).first

        assert_attributes({ ability_id: :SOLARPOWER, ability_index: 1 }, mon)
    end

    def test_no_ability_takes_the_first_without_a_warning
        mon = decode_team(team_code(ability: "")).first

        assert_equal [:BLAZE, 0, []], [mon.ability_id, mon.ability_index, @logged]
    end

    def test_illegal_ability_takes_the_first
        mon = decode_team(team_code(ability: "LEVITATE")).first

        assert_attributes({ ability_id: :BLAZE, ability_index: 0 }, mon)
    end

    def test_illegal_ability_logs_a_warning
        decode_team(team_code(ability: "LEVITATE"))

        assert_equal ["WARNING: Illegal ability LEVITATE for species CHARMANDER in team code. Using its first ability instead."], @logged
    end

    def test_items_type_and_moves_are_set
        code = team_code(ability: "SOLARPOWER", item1: "PRISM", item1_type: "FIRE", item2: "LEFTOVERS", moves: ["EMBER", "SCRATCH"])
        mon = decode_team(code).first

        assert_equal [[:PRISM, :LEFTOVERS], :FIRE, [:EMBER, :SCRATCH], []], [mon.items, mon.itemTypeChosen, mon.moves.map(&:id), @logged]
    end

    def test_a_second_item_it_cant_hold_is_dropped_with_a_warning
        mon = decode_team(team_code(item1: "CHARCOAL", item2: "LEFTOVERS")).first

        assert_equal [[:CHARCOAL], ["WARNING: CHARMANDER can't hold item LEFTOVERS in team code. Dropping it."]], [mon.items, @logged]
    end

    def test_an_item_type_without_a_type_setting_item_is_dropped_with_a_warning
        expected = ["WARNING: CHARMANDER has item type FIRE in team code but no item that sets a type. Dropping it."]
        mon = decode_team(team_code(item1: "CHARCOAL", item1_type: "FIRE")).first

        assert_equal [:NORMAL, expected], [mon.itemTypeChosen, @logged]
    end

    def test_the_default_normal_item_type_is_dropped_without_a_warning
        decode_team(team_code(item1_type: "NORMAL"))

        assert_empty @logged
    end

    def test_a_move_it_cant_learn_is_dropped_with_a_warning
        mon = decode_team(team_code(moves: ["SURF", "EMBER"])).first

        assert_equal [[:EMBER], ["WARNING: CHARMANDER can't learn move SURF in team code. Dropping it."]], [mon.moves.map(&:id), @logged]
    end

    def test_a_repeated_move_is_dropped_with_a_warning
        mon = decode_team(team_code(moves: ["EMBER", "EMBER"])).first

        assert_equal [[:EMBER], ["WARNING: CHARMANDER has move EMBER twice in team code. Dropping the repeat."]], [mon.moves.map(&:id), @logged]
    end

    def test_a_form_the_species_has_is_set
        mon = decode_team(team_code(form: 1)).first

        assert_equal 1, mon.form
    end

    def test_a_form_the_species_lacks_refuses_the_code
        error = assert_raises(TeamCodeDataError) { decode_team(team_code(form: 2)) }

        assert_equal "Charmander has no form 2 in this version of the game.", error.message
    end

    def test_a_species_id_naming_a_form_refuses_the_code
        assert_raises(TeamCodeFormatError) { decode_team(team_code(species: "CHARMANDER_1")) }
    end

    def test_an_unknown_id_refuses_the_code_naming_it
        expected = {
            team_code(species: "MISSINGNO") => "There's no Pokémon with the ID MISSINGNO in this version of the game.",
            team_code(ability: "MISSING") => "There's no ability with the ID MISSING in this version of the game.",
            team_code(item1: "MISSING") => "There's no item with the ID MISSING in this version of the game.",
            team_code(item1_type: "MISSING") => "There's no type with the ID MISSING in this version of the game.",
            team_code(item2: "MISSING") => "There's no item with the ID MISSING in this version of the game.",
            team_code(moves: ["EMBER", "MISSING"]) => "There's no move with the ID MISSING in this version of the game.",
        }
        messages = expected.keys.to_h { |code| [code, assert_raises(TeamCodeDataError) { decode_team(code) }.message] }

        assert_equal expected, messages
    end

    def test_a_level_out_of_range_refuses_the_code
        max_level = GameData::GrowthRate.max_level
        expected = [0, max_level + 1].map { |level| "Charmander is level #{level}, but levels go from 1 to #{max_level}." }
        messages = [0, max_level + 1].map { |level| assert_raises(TeamCodeDataError) { decode_team(team_code(level: level)) }.message }

        assert_equal expected, messages
    end

    def test_style_values_over_the_limits_refuse_the_code
        over_one = [STYLE_VALUE_MAX + 1, 0, 0, 0, 0]
        over_total = [STYLE_VALUE_MAX, STYLE_VALUE_MAX, STYLE_VALUE_TOTAL - (2 * STYLE_VALUE_MAX) + 1, 0, 0]

        [over_one, over_total].each { |styles| assert_raises(TeamCodeDataError) { decode_team(team_code(styles: styles)) } }
    end

    def test_style_values_at_the_limits_are_set
        styles = [STYLE_VALUE_MAX, STYLE_VALUE_MAX, STYLE_VALUE_TOTAL - (2 * STYLE_VALUE_MAX), 0, 0]
        mon = decode_team(team_code(styles: styles)).first

        assert_equal styles, mon.ev.values_at(:HP, :ATTACK, :DEFENSE, :SPECIAL_DEFENSE, :SPEED)
    end

    def test_more_pokemon_than_a_party_holds_refuses_the_code
        code = team_code(count: Settings::MAX_PARTY_SIZE + 1)

        assert_raises(TeamCodeDataError) { decode_team(code) }
    end

    def test_another_format_version_or_encoding_refuses_the_code
        codes = [team_code(format_version: POKE_PARTY_FORMAT_VERSION + 1), team_code(encoding: 1 << ENCODING_SHIFT)]

        codes.each { |code| assert_raises(TeamCodeFormatError) { decode_team(code) } }
    end

    def test_another_game_version_still_imports_with_a_warning
        other_version = team_code_game_version ^ (1 << VERSION_PATCH_SHIFT)
        expected = "WARNING: Team code is from game version #{format_team_code_game_version(other_version)}, " \
                   "but this is version #{format_team_code_game_version(team_code_game_version)}."
        party = decode_team(team_code(game_version: other_version))

        assert_equal [1, [expected]], [party.length, @logged]
    end

    def test_a_code_ending_in_a_newline_decodes
        party = decode_team("#{team_code(level: 7)}\n")

        assert_equal [7], party.map(&:level)
    end

    def test_a_cut_off_code_refuses_the_code
        assert_raises(TeamCodeFormatError) { decode_team(team_code[0...-4]) }
    end

    def test_a_missing_code_file_is_reported_without_raising
        @shown = []
        read_team_code("Tests/no_such_teamcode.txt")

        assert_equal [["Could not read team code from Tests/no_such_teamcode.txt."], 1], [@shown, @logged.length]
    end

    # The messages read_team_code shows for a file holding the code given.
    def shown_reading(code)
        @shown = []
        Dir.mktmpdir do |dir|
            path = File.join(dir, "teamcode.txt")
            File.write(path, code)
            read_team_code(path)
        end
        @shown
    end

    def test_a_code_in_another_layout_points_to_the_tectonic_export
        expected = ["Error reading team code. Make sure you're using the right format by clicking Advanced > Export for Tectonic on the website."]

        assert_equal expected, shown_reading(team_code(encoding: 1 << ENCODING_SHIFT))
    end

    def test_a_code_this_game_cant_load_says_why
        expected = ["Couldn't load the team code. Charmander is level 0, but levels go from 1 to #{GameData::GrowthRate.max_level}. " \
                    "The code may come from a different version of the game."]

        assert_equal expected, shown_reading(team_code(level: 0))
    end

    def test_a_pokemon_with_no_species_refuses_the_code
        assert_raises(TeamCodeFormatError) { decode_team(team_code(species: "")) }
    end

    # Cut after the form byte, so the next read finds nothing at all.
    def test_a_code_cut_off_between_fields_refuses_the_code
        bytes = team_code.tr("-_", "+/").unpack1("m")
        cut = [bytes[0...-4]].pack("m0").tr("+/", "-_").delete("=")

        assert_raises(TeamCodeFormatError) { decode_team(cut) }
    end

    def test_a_release_version_has_no_dev_label
        version = (3 << VERSION_MAJOR_SHIFT) | (1 << VERSION_MINOR_SHIFT) | (2 << VERSION_PATCH_SHIFT)

        assert_equal "3.1.2", format_team_code_game_version(version)
    end

    def test_only_a_dev_build_marks_its_codes_as_dev
        labels = [true, false].map do |dev|
            with_setting(:GAME_VERSION, "3.1.2") do
                with_setting(:DEV_VERSION, dev) { format_team_code_game_version(team_code_game_version) }
            end
        end

        assert_equal ["3.1.2 (dev)", "3.1.2"], labels
    end

    # Empty party slots are skipped.
    def test_an_encoded_team_decodes_to_the_same_pokemon
        mon = Pokemon.new(:CHARMANDER, 12)
        mon.ability_index = 1
        mon.setItems(%i[PRISM LEFTOVERS])
        mon.itemTypeChosen = :FIRE
        mon.ev[:SPEED] = 4
        decoded = decode_team(encode_team([mon, nil])).first

        assert_equal [12, :SOLARPOWER, %i[PRISM LEFTOVERS], :FIRE, 4, %i[SCRATCH]],
            [decoded.level, decoded.ability_id, decoded.items, decoded.itemTypeChosen, decoded.ev[:SPEED], decoded.moves.map(&:id)]
    end

    # read_team_code shows the player messages through pbMessage, which resolves to this.
    def pbMessage(message, *)
        @shown << message
    end

    private

    # A code of count identical Pokémon in decode_team's layout: a header (format version,
    # encoding, game version), then per Pokémon the species, ability, item, item type, second item
    # and four move ids, each a length byte and its characters, then the form byte and the style
    # values (HP, attack, defense, special defense, speed) and level as a u32.
    def team_code(count: 1, format_version: POKE_PARTY_FORMAT_VERSION, encoding: 0, game_version: team_code_game_version,
                  species: "CHARMANDER", ability: "", item1: "", item1_type: "", item2: "", moves: [], form: 0,
                  styles: [0, 0, 0, 0, 0], level: 5)
        bytes = [format_version, encoding].pack("CC") + [game_version].pack("n")
        ids = [species, ability, item1, item1_type, item2] + moves + ([""] * (4 - moves.length))
        stats = [STYLE_HP_SHIFT, STYLE_ATK_SHIFT, STYLE_DEF_SHIFT, STYLE_SDEF_SHIFT, STYLE_SPEED_SHIFT].zip(styles).sum { |shift, value| value << shift }
        count.times do
            ids.each { |id| bytes << [id.bytesize].pack("C") << id.b }
            bytes << [form].pack("C") << [stats | (level << LEVEL_SHIFT)].pack("N")
        end
        return [bytes].pack("m0").tr("+/", "-_").delete("=")
    end
end
