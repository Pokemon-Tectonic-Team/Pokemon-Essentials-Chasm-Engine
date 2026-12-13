require_relative "../../support/test_helper"

class PokeBattleMoveTest < Minitest::Test
    # flexMove?

    def test_only_a_flex_type_move_is_a_flex_move
        assert_predicate make_move(id: :FLEXMOVE, type: :FLEX), :flexMove?
        refute_predicate make_move(id: :FIREMOVE, type: :FIRE), :flexMove?
    end
end
