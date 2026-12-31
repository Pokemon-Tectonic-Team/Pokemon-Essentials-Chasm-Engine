require_relative "../../../support/test_helper"

class BattleActionUseItemTest < Minitest::Test
    # A battle in which the player's battler 0 chose to use an item.
    class ItemUseBattle < PokeBattle_Battle
        def initialize(item, is_replayed:, throw_result: true, owned_by_player: true) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @choices = [[:UseItem, item, 1, nil]]
            @battlers = [TestBattler.new(index: 0), TestBattler.new(index: 1)]
            @is_replayed = is_replayed
            @throw_result = throw_result
            @owned_by_player = owned_by_player
        end

        def pbOwnedByPlayer?(_idxBattler) = @owned_by_player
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

    def test_returning_an_item_without_a_bag_raises
        $PokemonBag = nil

        assert_raises(RuntimeError) { ItemUseBattle.new(:POTION, is_replayed: false).pbCancelChoice(0) }
    end

    def test_an_ai_trainers_unused_item_goes_back_to_its_items
        items = []
        battle = ItemUseBattle.new(:POTION, is_replayed: false, owned_by_player: false)
        battle.stub(:pbGetOwnerItems, items) { battle.pbCancelChoice(0) }

        assert_equal [:POTION], items
    end

    def test_an_unused_item_for_a_trainer_without_items_is_dropped
        battle = ItemUseBattle.new(:POTION, is_replayed: false, owned_by_player: false)

        assert_nil(battle.stub(:pbGetOwnerItems, nil) { battle.pbReturnUnusedItemToBag(:POTION, 0) })
    end

    # Answers the Pokémon's egg? query; records the scene's messages.
    class Mon
        def initialize(egg) = @egg = egg
        def egg? = @egg
    end

    class Scene
        attr_reader :messages

        def initialize = @messages = []
        def pbDisplay(message) = @messages.push(message)
    end

    def can_use_item?(battler)
        ItemUseBattle.new(:POTION, is_replayed: false).pbCanUseItemOnPokemon?(:POTION, Mon.new(false), battler, Scene.new)
    end

    def test_an_item_can_be_used_on_a_pokemon_with_no_battler
        assert can_use_item?(nil)
    end

    def test_an_item_can_be_used_on_a_battler_without_embargo
        assert can_use_item?(TestBattler.new)
    end

    def test_embargo_prevents_an_items_use
        scene = Scene.new
        battler = TestBattler.new(effects: { Embargo: true }, name: "Foe")
        usable = ItemUseBattle.new(:POTION, is_replayed: false)
                              .pbCanUseItemOnPokemon?(:POTION, Mon.new(false), battler, scene)

        assert_equal [false, ["Embargo's effect prevents the item's use on Foe!"]], [usable, scene.messages]
    end
end
