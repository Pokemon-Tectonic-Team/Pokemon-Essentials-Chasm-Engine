require_relative "../../support/test_helper"

class GlobalMetadataTest < Minitest::Test
    # The regional Dexes, which the game loads from a file into $PokemonTemp.
    PokemonTemp = Struct.new(:regionalDexes)

    def teardown
        $PokemonTemp = nil
    end

    def new_metadata(regional_dexes)
        $PokemonTemp = PokemonTemp.new(regional_dexes)
        PokemonGlobalMetadata.new
    end

    # initialize

    def test_a_new_game_keeps_a_dex_index_per_region_plus_the_national_dex
        metadata = new_metadata([[], []])

        assert_equal [0, [0, 0, 0]], [metadata.pokedexDex, metadata.pokedexIndex]
    end

    def test_a_game_without_regions_starts_on_the_national_dex
        metadata = new_metadata([])

        assert_equal [-1, [0]], [metadata.pokedexDex, metadata.pokedexIndex]
    end

    # MasterDex starring

    def test_an_unseen_species_is_unstarred_and_recorded_so
        metadata = PokemonGlobalMetadata.allocate

        assert_equal [false, { PIDGEY: false }], [metadata.speciesStarred?(:PIDGEY), metadata.pokedexStars]
    end

    def test_toggling_stars_an_unseen_species_and_flips_a_known_one
        metadata = PokemonGlobalMetadata.allocate
        metadata.toggleStarred(:PIDGEY)
        metadata.setStarred(:RATTATA)
        metadata.toggleStarred(:RATTATA)

        assert_equal({ PIDGEY: true, RATTATA: false }, metadata.pokedexStars)
    end
end
