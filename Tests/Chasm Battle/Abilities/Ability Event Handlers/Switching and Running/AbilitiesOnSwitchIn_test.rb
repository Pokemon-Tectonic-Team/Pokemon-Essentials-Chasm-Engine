require_relative "../../../../support/test_helper"

# FALSEFRONT giving its user a third type.
class AbilitiesOnSwitchInTest < Minitest::Test
    # Has attacking moves of the types given.
    class FrontBattler < TestBattler
        attr_accessor :attacking_types

        def pbHasAttackingType?(type) = attacking_types.include?(type)
        def showMyAbilitySplash(*) = nil
        def hideMyAbilitySplash = nil
    end

    def setup
        %i[FIGHTING DARK FAIRY].each { |type| create_type(id: type) }
        @battle = OptionTestBattle.new
    end

    def trigger(*attacking_types)
        battler = FrontBattler.new(battle: @battle)
        battler.attacking_types = attacking_types
        BattleHandlers.triggerAbilityOnSwitchIn(:FALSEFRONT, battler, @battle)
        battler
    end

    def test_false_front_adds_the_type_picked
        battler = trigger

        assert_equal [battler, %w[Fighting Dark Fairy], 0], @battle.asked
        assert_equal [[:Type3, :FAIRY]], battler.applied_effects
    end

    def test_false_fronts_ai_default_is_the_last_type_it_can_attack_with
        trigger(:FIGHTING, :DARK)

        assert_equal 1, @battle.asked.last
    end
end
