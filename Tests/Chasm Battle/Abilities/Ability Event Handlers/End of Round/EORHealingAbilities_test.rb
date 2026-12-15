require_relative "../../../../support/test_helper"

# DIRECTCURRENT turning Special Attack into Speed or healing.
class EORHealingAbilitiesTest < Minitest::Test
    # Records the stat changes and healing asked of it.
    class CurrentBattler < TestBattler
        attr_reader :changes

        def pbCanLowerStatStep?(*, **) = true
        def tryLowerStat(stat, *) = (@changes ||= []) << [:lower, stat]
        def tryRaiseStat(stat, *) = @changes << [:raise, stat]
        def applyFractionalHealing(fraction) = @changes << [:heal, fraction]
        def showMyAbilitySplash(*) = nil
        def hideMyAbilitySplash = nil
    end

    def trigger(battle)
        battler = CurrentBattler.new(battle: battle)
        BattleHandlers.triggerEORHealingAbility(:DIRECTCURRENT, battler, battle)
        battler
    end

    def test_direct_current_heals_when_healing_is_picked
        battle = OptionTestBattle.new
        battler = trigger(battle)

        assert_equal [battler, %w[Speed Healing], 0], battle.asked
        assert_equal [[:lower, :SPECIAL_ATTACK], [:heal, DIRECT_CURRENT_HEALING_FRACTION]], battler.changes
    end

    def test_direct_current_raises_speed_when_speed_is_picked
        battle = OptionTestBattle.new
        battler = battle.stub(:pbChooseTriggeredOption, ->(_battler, options, *, **) { options.first }) { trigger(battle) }

        assert_equal [[:lower, :SPECIAL_ATTACK], %i[raise SPEED]], battler.changes
    end
end
