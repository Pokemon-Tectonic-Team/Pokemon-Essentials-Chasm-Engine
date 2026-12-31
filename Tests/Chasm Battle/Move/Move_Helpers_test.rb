require_relative "../../support/test_helper"

class MoveHelpersTest < Minitest::Test
    # A battle against a wild Pokémon, whose items the player keeps on taking them.
    class WildBattle < TestBattle
        attr_reader :is_replayed

        def initialize(is_replayed:)
            super()
            @is_replayed = is_replayed
        end

        def wildBattle? = true
        def trainerBattle? = false
        def bossBattle? = false
        def stolenItemTurnsToDust?(_item = nil) = false
    end

    # Records the items the player would be given, in place of the global that gives them.
    class ReceivingMove < PokeBattle_Move
        def received = @received ||= []
        def pbReceiveItem(item) = received.push(item)
    end

    class ItemHolder < TestBattler
        attr_accessor :initialItems

        def opposes?(_other = 0) = @index.odd?
        def canAddItem?(_item = nil, _stolen = false) = true
        def setInitialItems(items) = @initialItems = items
        def hasInitialItem?(item) = Array(@initialItems).include?(item)
        def firstItem = @items.first
        def pbHeldItemTriggerCheck = nil
    end

    def setup
        %i[ORANBERRY LEFTOVERS].each { |id| create_item(id: id) }
    end

    # Yields the move, the player's battler and the wild one.
    # @return [Array] the items the player received, then those each battler holds
    def items_after(is_replayed:, user_items: [])
        battle = WildBattle.new(is_replayed: is_replayed)
        user = ItemHolder.new(index: 0, items: user_items, battle: battle)
        target = ItemHolder.new(index: 1, items: [:LEFTOVERS], battle: battle)
        target.setInitialItems([:LEFTOVERS])
        move = make_move(ReceivingMove, battle: battle)
        yield move, user, target
        [move.received, user.items, target.items]
    end

    def steal(is_replayed:)
        items_after(is_replayed: is_replayed) { |move, user, target| move.stealItem(user, target, :LEFTOVERS) }
    end

    def exchange(is_replayed:)
        items_after(is_replayed: is_replayed, user_items: [:ORANBERRY]) { |move, user, target| move.exchangeItems(user, target) }
    end

    def test_an_item_stolen_from_a_wild_pokemon_is_received
        assert_equal [[:LEFTOVERS], [], []], steal(is_replayed: false)
    end

    def test_a_replayed_theft_from_a_wild_pokemon_gives_nothing
        assert_equal [[], [], []], steal(is_replayed: true)
    end

    def test_an_item_exchanged_with_a_wild_pokemon_is_received
        assert_equal [[:LEFTOVERS], [], [:ORANBERRY]], exchange(is_replayed: false)
    end

    def test_a_replayed_exchange_with_a_wild_pokemon_gives_nothing
        assert_equal [[], [], [:ORANBERRY]], exchange(is_replayed: true)
    end
end
