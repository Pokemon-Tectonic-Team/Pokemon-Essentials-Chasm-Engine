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

    # decode_team reports through echoln, which resolves to this, since it runs with the test as self.
    def echoln(message)
        @logged << message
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
