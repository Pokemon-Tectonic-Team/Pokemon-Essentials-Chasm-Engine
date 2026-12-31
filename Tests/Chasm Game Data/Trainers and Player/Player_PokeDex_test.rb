require_relative "../../support/test_helper"

class PlayerPokedexTest < Minitest::Test
    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    def setup
        create_species(id: :PIDGEY)
        create_species(id: :RATTATA)
    end

    def teardown
        $PokemonTemp = nil
    end

    # A Pokédex for a game with the regional Dexes given, each a list of species.
    def pokedex(regional_dexes = [])
        $PokemonTemp = PokemonTemp.new(regional_dexes)
        Player::Pokedex.new
    end

    def test_inspect_ends_with_the_seen_and_owned_counts
        dex = pokedex
        dex.set_seen(:PIDGEY)
        dex.set_seen(:RATTATA)
        dex.set_owned(:PIDGEY)

        assert_match(/ seen: 2, owned: 1>\z/, dex.inspect)
    end

    def test_registering_counts_a_form_once_whichever_genders_were_seen
        dex = pokedex
        dex.register(:PIDGEY, 1)
        dex.register(:PIDGEY, 2)

        assert_equal [1, [1, 0], true], [dex.seen_forms_count(:PIDGEY), dex.last_form_seen(:PIDGEY), dex.seen?(:PIDGEY)]
    end

    def test_a_shadow_pokemon_owned_is_recorded_apart_from_the_owned_species
        dex = pokedex
        dex.set_shadow_pokemon_owned(:PIDGEY)

        assert_equal [true, false], [dex.owned_shadow_pokemon?(:PIDGEY), dex.owned?(:PIDGEY)]
    end

    def test_the_national_dex_is_locked_and_unlocked_as_the_last_dex
        dex = pokedex([[:PIDGEY]])
        dex.unlock(-1)
        unlocked = dex.unlocked?(1)
        dex.lock(5)

        assert_equal [true, false], [unlocked, dex.unlocked?(-1)]
    end

    # refresh_accessible_dexes, where the Dex shown doesn't depend on the player's location

    def accessible_dexes(dex, &)
        with_setting(:USE_CURRENT_REGION_DEX, false) do
            dex.instance_eval(&) if block_given?
            dex.refresh_accessible_dexes
        end
        dex.accessible_dexes
    end

    def test_the_lone_national_dex_is_accessible_once_a_species_is_seen
        assert_empty accessible_dexes(pokedex)
        assert_equal [-1], accessible_dexes(pokedex) { set_seen(:PIDGEY, false) }
    end

    def test_regional_dexes_are_accessible_when_unlocked_and_seen_in_and_the_national_dex_comes_last
        dex = pokedex([[:PIDGEY], [:RATTATA]])
        dexes = accessible_dexes(dex) do
            set_seen(:PIDGEY, false)
            unlock(-1)
        end

        assert_equal [0, -1], dexes
    end
end
