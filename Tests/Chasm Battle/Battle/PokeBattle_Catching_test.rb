require_relative "../../support/test_helper"

class PokeBattleCatchingTest < Minitest::Test
    CaughtPokemon = Struct.new(:happiness)

    # The end of a battle in which one Pokémon was caught.
    class CatchBattle < PokeBattle_Battle
        attr_accessor :is_replayed, :ballsUsed
        attr_reader :registered

        def initialize(caught, is_replayed:) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @caughtPokemon = [caught]
            @is_replayed = is_replayed
            @ballsUsed = 3
            @registered = []
        end

        def pbPlayer = self
        def pokedex = self

        # The first thing storing a catch does. Stops there, before the prompts.
        def register(pkmn)
            @registered.push(pkmn)
            throw :registered
        end
    end

    def setup
        $PokemonGlobal = PokemonGlobalMetadata.allocate
        @caught = CaughtPokemon.new(70)
    end

    def teardown
        $PokemonGlobal = nil
    end

    def registered_at_end(is_replayed:)
        battle = CatchBattle.new(@caught, is_replayed: is_replayed)
        catch(:registered) { battle.pbRecordAndStoreCaughtPokemon }
        battle.registered
    end

    def test_a_catch_is_registered_at_the_battles_end
        assert_equal [@caught], registered_at_end(is_replayed: false)
    end

    def test_a_replayed_catch_is_not_registered_or_stored
        assert_empty registered_at_end(is_replayed: true)
    end

    def test_a_catch_is_counted_for_its_ball
        BallHandlers.onCatch(:FRIENDBALL, CatchBattle.new(@caught, is_replayed: false), @caught)

        assert_equal({ FRIENDBALL: 1 }, $PokemonGlobal.capture_counts_per_ball)
    end

    def test_a_replayed_catch_has_its_balls_effect_but_is_not_counted
        battle = CatchBattle.new(@caught, is_replayed: true)
        BallHandlers.onCatch(:FRIENDBALL, battle, @caught)

        assert_equal [200, 0, nil], [@caught.happiness, battle.ballsUsed, $PokemonGlobal.capture_counts_per_ball]
    end
end
