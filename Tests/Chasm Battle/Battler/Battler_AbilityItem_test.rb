require_relative "../../support/test_helper"

class BattlerAbilityItemTest < Minitest::Test
    class AbilityLossBattle < TestBattle
        def pbEndPrimordialWeather; end
    end

    # A TestBattler with real ability queries that skips the form and effect upkeep
    # pbOnAbilitiesLost does before its item drop, and records each item removed.
    class AbilityLossBattler < TestBattler
        attr_reader :removed

        def initialize(abilities: [], **keywords)
            super
            @ability_ids = abilities
            @removed = []
        end

        def disableEffect(_effect, _ignoreFainted = false); end
        def pbCheckFormOnWeatherChange(_abilityLossCheck = false); end

        def removeItem(item)
            @removed.push(item)
            super
        end
    end

    def setup
        create_ability(id: :BOTHHANDS, flags: ["MultipleItems"])
        create_ability(id: :PLAIN)
        create_item(id: :KEPT, name: "Kept")
        create_item(id: :FIRST, name: "First")
        create_item(id: :SECOND, name: "Second")
        @battle = AbilityLossBattle.new
    end

    def make_battler(abilities)
        AbilityLossBattler.new(abilities: abilities, items: %i[KEPT FIRST SECOND], battle: @battle)
    end

    def test_losing_a_multiple_items_ability_removes_all_but_the_first_item_one_by_one
        battler = make_battler([:PLAIN])
        battler.pbOnAbilitiesLost([:BOTHHANDS])

        assert_equal %i[FIRST SECOND], battler.removed
        assert_equal [:KEPT], battler.items
        assert_equal ["Test dropped all of its items except Kept!"], @battle.messages
    end

    def test_keeping_a_multiple_items_ability_drops_nothing
        battler = make_battler([:BOTHHANDS])
        battler.pbOnAbilitiesLost(%i[BOTHHANDS PLAIN])

        assert_empty battler.removed
        assert_empty @battle.messages
    end
end
