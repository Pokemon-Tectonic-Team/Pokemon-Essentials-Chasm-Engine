require_relative "../../../support/test_helper"

class BattleActionUseItemTest < Minitest::Test
    # A battle in which the player's battler 0 chose to use an item.
    class ItemUseBattle < PokeBattle_Battle
        def initialize(item, is_replayed:, throw_result: true) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @choices = [[:UseItem, item, 1, nil]]
            @battlers = [TestBattler.new(index: 0), TestBattler.new(index: 1)]
            @is_replayed = is_replayed
            @throw_result = throw_result
        end

        def pbOwnedByPlayer?(_idxBattler) = true
        def pbThrowPokeBall(_idxBattler, _ball) = @throw_result
        def throw_ball(ball) = pbUsePokeBallInBattle(ball, 1, @battlers[0])
    end

    def setup
        $PokemonBag = PokemonBag.new
        create_item(id: :POTION, battle_use: 1)
        create_item(id: :POKEBALL, battle_use: 4, flags: ["PokeBall"])
    end

    def teardown
        $PokemonBag = nil
    end

    def in_bag_after_cancelling(is_replayed:)
        battle = ItemUseBattle.new(:POTION, is_replayed: is_replayed)
        battle.pbCancelChoice(0)
        $PokemonBag.pbQuantity(:POTION)
    end

    def in_bag_after_throwing(is_replayed:, throw_result:)
        ItemUseBattle.new(:POKEBALL, is_replayed: is_replayed, throw_result: throw_result).throw_ball(:POKEBALL)
        $PokemonBag.pbQuantity(:POKEBALL)
    end

    def test_an_unused_item_goes_back_to_the_bag
        assert_equal 1, in_bag_after_cancelling(is_replayed: false)
    end

    def test_a_replayed_unused_item_is_not_added_to_the_bag
        assert_equal 0, in_bag_after_cancelling(is_replayed: true)
    end

    def test_a_recovered_ball_goes_back_to_the_bag
        assert_equal 1, in_bag_after_throwing(is_replayed: false, throw_result: false)
    end

    def test_a_used_ball_does_not_go_back_to_the_bag
        assert_equal 0, in_bag_after_throwing(is_replayed: false, throw_result: true)
    end

    def test_a_replayed_recovered_ball_is_not_added_to_the_bag
        assert_equal 0, in_bag_after_throwing(is_replayed: true, throw_result: false)
    end
end
