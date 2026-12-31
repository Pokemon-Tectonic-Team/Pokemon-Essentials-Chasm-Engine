require_relative "../../../support/test_helper"

class RecoilMoveCodesTest < Minitest::Test
    # A TestBattler with only attacking moves, all known to the AI, and no mental block, that takes
    # indirect damage or not, as given, and records each fraction of HP it loses.
    class AttackerBattler < TestBattler
        attr_reader :hp_lost

        def initialize(indirect_damage: true, **keywords)
            super(**keywords)
            @indirect_damage = indirect_damage
            @hp_lost = []
        end

        def mentalBlockActiveAI? = false
        def unknownMovesCountAI = 0
        def hasStatusMove? = false
        def takesIndirectDamage?(_showMsg = false, _aiCheck = false) = @indirect_damage

        def applyFractionalDamage(fraction, _showDamageAnimation = true, *)
            @hp_lost << fraction
        end
    end

    def ray_of_rage(battle = TestBattle.new)
        make_move(PokeBattle_Move_DisableUserStatusMoves4UserLosesTenthOfTotalHP, battle: battle, base_damage: 90)
    end

    def test_ray_of_rage_taunts_its_user_and_costs_a_tenth_of_its_hp
        battle = TestBattle.new
        user = AttackerBattler.new
        ray_of_rage(battle).pbEffectAfterAllHits(user, AttackerBattler.new)

        assert_equal [[[:Taunt, 4]], [0.1], ["Test lost some of its HP!"]],
                     [user.applied_effects, user.hp_lost, battle.messages]
    end

    def test_ray_of_rage_costs_no_hp_from_a_user_immune_to_indirect_damage
        user = AttackerBattler.new(indirect_damage: false)
        ray_of_rage.pbEffectAfterAllHits(user, AttackerBattler.new)

        assert_equal [[[:Taunt, 4]], []], [user.applied_effects, user.hp_lost]
    end

    def test_ray_of_rage_does_nothing_to_its_user_if_the_target_was_unaffected
        user = AttackerBattler.new
        target = AttackerBattler.new
        target.damageState.unaffected = true
        ray_of_rage.pbEffectAfterAllHits(user, target)

        assert_empty user.applied_effects
    end

    def test_ray_of_rage_scores_only_its_hp_cost_for_a_user_without_status_moves
        user = AttackerBattler.new(hp: 100, totalhp: 100)

        assert_in_delta(-8, ray_of_rage.getEffectScore(user, AttackerBattler.new)) # -80 * 0.1
    end
end
