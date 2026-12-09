require_relative "../../../support/test_helper"

class BattlerEffectsTest < Minitest::Test
    # A TestBattle that records each move animation played as [move, user].
    class AnimationTestBattle < TestBattle
        attr_reader :animations

        def initialize(**)
            super
            @animations = []
        end

        def pbAnimation(move, user, _targets, _hitNum = 0)
            @animations << [move, user]
        end
    end

    # :FaultStress

    def test_fault_stress_is_named_for_its_move_and_resets_each_round
        effect = GameData::BattleEffect.get(:FaultStress)

        assert_attributes({ name: "Fault Stress", resets_eor: true }, effect)
    end

    def test_applying_fault_stress_animates_and_announces_it
        battle = AnimationTestBattle.new
        user = TestBattler.new(name: "Golem", effects: { FaultStress: true })
        GameData::BattleEffect.get(:FaultStress).apply_battler(battle, user)

        assert_equal [[:WORKUP, user]], battle.animations
        assert_equal ["Golem is building up stress!"], battle.messages
    end
end
