require_relative "../../support/test_helper"

# pbGetOpposingIndicesInOrder: which foes count as most opposite a battler.
class PokeBattleBattleTest < Minitest::Test
    # Has only side sizes.
    class SizedBattle < PokeBattle_Battle
        def initialize(side_sizes) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = side_sizes
        end
    end

    def order(side_sizes, index) = SizedBattle.new(side_sizes).pbGetOpposingIndicesInOrder(index)

    # A Cable Club client sees itself as side 0 and the other client's battler i
    # as i ^ 1, so each client's answer for a battler has to be the same battler.
    def test_each_side_orders_its_foes_as_the_mirrored_battle_does
        mismatches = []
        [1, 2, 3].product([1, 2, 3]).each do |sizes|
            (1...(sizes[1] * 2)).step(2).each do |index|
                mirrored = order(sizes.reverse, index ^ 1).map { |i| i ^ 1 }
                mismatches.push([sizes, index]) if order(sizes, index) != mirrored
            end
        end

        assert_empty mismatches
    end

    def test_the_middle_foe_in_triples_breaks_ties_as_the_middle_player_does
        assert_equal [2, 4, 0], order([3, 3], 3)
    end
end
