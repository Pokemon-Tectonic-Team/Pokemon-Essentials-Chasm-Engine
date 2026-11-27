require_relative "../../support/test_helper"

class UtilitiesTeamCodeTest < Minitest::Test
    GameTemp = Struct.new(:in_battle)

    def setup
        create_item(id: :SHINYCHARM)
        create_ability(id: :BLAZE)
        create_ability(id: :SOLARPOWER)
        create_ability(id: :LEVITATE)
        # No happiness, so decode_team rolls no traits, likes or dislikes.
        create_species(id: :CHARMANDER, abilities: [:BLAZE, :SOLARPOWER], happiness: 0)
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

    def test_legal_ability_sets_its_index
        mon = decode_team(team_code(ability: "SOLARPOWER")).first

        assert_attributes({ ability_id: :SOLARPOWER, ability_index: 1 }, mon)
    end

    def test_no_ability_takes_the_first_without_a_warning
        mon = decode_team(team_code(ability: "")).first

        assert_equal [:BLAZE, 0, []], [mon.ability_id, mon.ability_index, @logged]
    end

    def test_illegal_ability_is_kept_with_index_zero
        mon = decode_team(team_code(ability: "LEVITATE")).first

        assert_attributes({ ability_id: :LEVITATE, ability_index: 0 }, mon)
    end

    def test_illegal_ability_logs_a_warning
        decode_team(team_code(ability: "LEVITATE"))

        assert_equal ["WARNING: Illegal ability LEVITATE for species CHARMANDER in team code."], @logged
    end

    private

    # A one-Charmander code in decode_team's layout: a header (format version, encoding, game
    # version), then the species, ability, item, item type, second item and four move ids, each a
    # length byte and its characters, then the form byte and the style values and level as a u32.
    def team_code(ability:)
        bytes = [1, 0].pack("CC") + [0].pack("n")
        ["CHARMANDER", ability, "", "", "", "", "", "", ""].each { |id| bytes << [id.length].pack("C") << id }
        bytes << [0].pack("C") << [5 << LEVEL_SHIFT].pack("N")
        return [bytes].pack("m0").tr("+/", "-_").delete("=")
    end
end
