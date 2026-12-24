require_relative "../../../../support/test_helper"

class MoveMakeHitAllNearFoesTest < Minitest::Test
    def hits_all_near_foes?(ability, move)
        BattleHandlers.triggerMoveMakeHitAllNearFoesAbility(ability, nil, move, [:WATER], nil)
    end

    # WAVEBRINGER

    def test_wavebringer_makes_tsunami_hit_all_near_foes
        assert hits_all_near_foes?(:WAVEBRINGER, make_move(id: :TSUNAMI))
    end

    def test_wavebringer_leaves_other_moves
        refute hits_all_near_foes?(:WAVEBRINGER, make_move(id: :SURF))
    end
end
