require_relative "../../support/test_helper"

class TutorialsTest < Minitest::Test
    # Global metadata as an old save loads it, without the newer flags set.
    def setup
        $PokemonGlobal = PokemonGlobalMetadata.allocate
    end

    def teardown
        $PokemonGlobal = nil
    end

    # Runs block with playTutorial recording each tutorial's messages instead of showing them.
    def played_tutorials(&)
        played = []
        stub(:playTutorial, ->(messages) { played << messages }, &)
        played
    end

    # playFlexMovesTutorial

    def test_the_flex_moves_tutorial_is_unseen_on_an_old_save
        refute $PokemonGlobal.flexMovesTutorialized
    end

    def test_the_flex_moves_tutorial_explains_flex_moves_and_is_marked_seen
        played = played_tutorials { playFlexMovesTutorial }

        assert_equal 1, played.length
        assert_includes played.first.first, "Flex-type moves change type"
        assert $PokemonGlobal.flexMovesTutorialized
    end
end
