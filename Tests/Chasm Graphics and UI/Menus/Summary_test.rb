require_relative "../../support/test_helper"

class PokemonSummaryScreenTest < Minitest::Test
    # A summary scene that records how it was started.
    class Scene
        attr_reader :started

        def pbStartScene(*args, **opts) = @started = [args, opts]
        def pbScene = :result
        def pbEndScene = nil
    end

    def test_the_screen_shows_markings_by_default
        scene = Scene.new
        PokemonSummaryScreen.new(scene).pbStartScreen([:pkmn], 0)

        assert_equal [[[:pkmn], 0, nil], { markings: true }], scene.started
    end

    def test_a_screen_without_markings_starts_its_scene_without_them_and_no_battle
        scene = Scene.new
        result = PokemonSummaryScreen.new(scene, markings: false).pbStartScreen([:pkmn], 0)

        assert_equal [:result, [[[:pkmn], 0, nil], { markings: false }]], [result, scene.started]
    end
end
