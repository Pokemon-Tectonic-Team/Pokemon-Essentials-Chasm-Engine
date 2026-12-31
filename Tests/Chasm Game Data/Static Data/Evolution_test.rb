require_relative "../../support/test_helper"

# The level-up evolution methods that read the player's party.
class EvolutionPartyTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_type(id: :DARK)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :POOCHYENA, type1: :DARK, abilities: [:RUNAWAY], happiness: 0)
    end

    def teardown
        $Trainer = nil
    end

    def evolves_with_party?(*species)
        $Trainer = NPCTrainer.new("Blue", :RIVAL)
        $Trainer.party = species.map { |id| make_pokemon(id, level: 20) }
        GameData::Evolution.get(:LevelDarkInParty).call_level_up(make_pokemon(:EEVEE, level: 20), 20, true)
    end

    def test_a_dark_type_in_the_party_allows_the_evolution
        assert_equal [true, false], [evolves_with_party?(:EEVEE, :POOCHYENA), evolves_with_party?(:EEVEE)]
    end
end
