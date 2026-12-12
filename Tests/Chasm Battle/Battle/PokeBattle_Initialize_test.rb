require_relative "../../support/test_helper"

# aiAutoKnowsMove?: which moves the AI knows on sight, given a Pokémon's move or a battle move.
class PokeBattleInitializeTest < Minitest::Test
    # A real battle with no state: aiAutoKnowsMove? reads none.
    class StatelessBattle < PokeBattle_Battle
        def initialize; end # rubocop:disable Lint/MissingSuper -- a fake: skips the real initializer by design
    end

    def setup
        @battle = StatelessBattle.new
    end

    def test_a_pokemons_move_is_read_from_its_data
        create_move(id: :FLEXMOVE, type: :FLEX, total_pp: 1)

        assert @battle.aiAutoKnowsMove?(Pokemon::Move.new(:FLEXMOVE), nil)
    end

    # The move's data alone would ask the Pokémon, which is nil here, so only the move as given
    # can answer.
    def test_a_battle_move_is_read_as_it_is
        move = make_move(battle: @battle, category: 2)

        move.stub(:aiAutoKnows?, true) do
            assert @battle.aiAutoKnowsMove?(move, nil)
        end
    end
end
