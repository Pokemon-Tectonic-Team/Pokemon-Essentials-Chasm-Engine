require_relative "../../../../support/test_helper"

# DIRECTCURRENT turning Special Attack into Speed or healing, REJUVENATE and LIFELINE.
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

    # REJUVENATE

    # Records each effect disabled.
    class RejuvenateBattler < TestBattler
        attr_reader :disabled

        def disableEffect(effect) = (@disabled ||= []) << effect
    end

    # A TestBattle with a scene that ignores refreshes.
    class SceneBattle < TestBattle
        def scene = Struct.new(:pbRefresh).new
    end

    def rejuvenate(effects)
        battle = SceneBattle.new
        battler = RejuvenateBattler.new(battle: battle, effects: effects)
        BattleHandlers.triggerEORHealingAbility(:REJUVENATE, battler, battle)
        [battler.disabled, battle.messages]
    end

    def test_rejuvenate_clears_only_purgeable_and_mental_effects
        disabled, messages = rejuvenate({ BurnUp: true, Disable: 2, JugglingThrown: true })

        assert_equal [%i[BurnUp Disable], ["Test rejuvenates itself!"]], [disabled, messages]
    end

    def test_rejuvenate_does_nothing_without_such_effects
        assert_equal [nil, []], rejuvenate({ JugglingThrown: true })
    end

    # LIFELINE

    # A party member that records how much it was healed by.
    class Member
        attr_reader :name, :hp, :totalhp, :healed

        def initialize(name, hp: 1, totalhp: 2, fainted: false)
            @name = name
            @hp = hp
            @totalhp = totalhp
            @fainted = fainted
        end

        def fainted? = @fainted
        def healBy(amount) = @healed = amount
    end

    # A TestBattle with a party, where party index 0 is on the field, that samples the last choice.
    class LifelineBattle < TestBattle
        def initialize(party)
            super()
            @party = party
        end

        def pbParty(_idxBattler) = @party
        def pbFindBattler(partyIndex, _idxBattler) = partyIndex.zero?
        def pbRandomSample(choices) = choices.last
    end

    def lifeline(party, healed: 5)
        battle = LifelineBattle.new(party)
        battler = TestBattler.new(battle: battle)
        battler.stub(:applyFractionalHealing, healed) { BattleHandlers.triggerEORHealingAbility(:LIFELINE, battler, battle) }
        battle.messages
    end

    def test_lifeline_also_heals_a_hurt_benched_member_by_as_much
        party = [Member.new("Out"), nil, Member.new("Fainted", fainted: true), Member.new("Full", hp: 2), Member.new("Hurt")]

        assert_equal [["Test also heals Hurt!"], 5], [lifeline(party), party.last.healed]
    end

    def test_lifeline_heals_no_one_else_without_healing_itself_or_a_hurt_benched_member
        assert_empty lifeline([nil, Member.new("Hurt")], healed: 0)
        assert_empty lifeline([Member.new("Out"), Member.new("Full", hp: 2)])
    end
end
