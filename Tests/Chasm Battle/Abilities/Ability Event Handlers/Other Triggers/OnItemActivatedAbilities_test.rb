require_relative "../../../../support/test_helper"

# JUGGLING passing on its user's own item.
class OnItemActivatedAbilitiesTest < Minitest::Test
    # Picks the last option, recording what it was asked.
    class JugglingBattle < TestBattle
        attr_reader :asked

        def pbChooseTriggeredOption(battler, options, names, _prompt)
            @asked = [battler, names]
            options.last
        end
    end

    # A TestBattler with allies, which holds any item and has no item triggers.
    class JugglingBattler < TestBattler
        attr_accessor :allies

        def eachAlly(&) = @allies.each(&)
        def canAddItem?(_item) = true
        def pbHeldItemTriggerCheck; end
    end

    def test_the_owner_picks_the_ally_that_gets_the_item
        create_item(id: :ORANBERRY)
        user = JugglingBattler.new(index: 0, name: "User")
        user.allies = [JugglingBattler.new(index: 2, name: "Left"), JugglingBattler.new(index: 4, name: "Right")]
        battle = JugglingBattle.new
        BattleHandlers.triggerOnItemActivatedAbility(:JUGGLING, user, :ORANBERRY, battle)

        assert_equal [user, %w[Left Right]], battle.asked
        assert_equal [[], [:ORANBERRY]], user.allies.map(&:items)
    end
end
