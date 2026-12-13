require_relative "../../support/test_helper"

class BattlerUseMoveSuccessChecksTest < Minitest::Test
    # A side with no effects active.
    class EmptySide
        def effectActive?(_effect) = false
    end

    # A TestBattle with what pbCanChooseMove? reads before and after the ability checks: no gravity,
    # no foes, and two empty sides.
    class MoveChoiceTestBattle < TestBattle
        def sides = [EmptySide.new, EmptySide.new]
        def gravityIntensified? = false
        def eachOtherSideBattler(_idxBattler = 0); end
    end

    # A TestBattler of the types given, never poisoned by Neurotoxin.
    class TypedTestBattler < TestBattler
        def initialize(types: [], **keywords)
            super(**keywords)
            @types = types
            @lastMoveUsedTypes = []
        end

        def pbHasType?(type) = @types.include?(type)
        def neurotoxined? = false
    end

    # Whether a Fire-type battler with ability may choose a move of type, and the messages shown.
    # The move's id defaults to one per type and category, so one test can try several.
    def choose(ability, type, id: nil, category: 0)
        battle = MoveChoiceTestBattle.new
        user = TypedTestBattler.new(battle: battle, abilities: [ability], types: [:FIRE])
        move = make_move(battle: battle, id: id || :"#{type}#{category}", type: type, category: category)
        [user.pbCanChooseMove?(move, false), battle.messages]
    end

    # Aurora Prism

    def test_aurora_prism_blocks_damaging_moves_of_its_own_type_or_flex
        expected = [false, ["Test cannot use moves of its own types!"]]

        assert_equal expected, choose(:AURORAPRISM, :FIRE)
        assert_equal expected, choose(:AURORAPRISM, :FLEX)
    end

    def test_aurora_prism_allows_other_types_and_status_moves
        assert_equal [true, []], choose(:AURORAPRISM, :WATER)
        assert_equal [true, []], choose(:AURORAPRISM, :FIRE, category: 2)
    end

    # Typing Trojan

    def test_typing_trojan_blocks_moves_not_of_its_own_type
        assert_equal [false, ["Test cannot use moves, that aren't of its own types!"]], choose(:TYPINGTROJAN, :WATER)
    end

    def test_typing_trojan_allows_its_own_type_flex_and_struggle
        assert_equal [true, []], choose(:TYPINGTROJAN, :FIRE)
        assert_equal [true, []], choose(:TYPINGTROJAN, :FLEX)
        assert_equal [true, []], choose(:TYPINGTROJAN, :WATER, id: :STRUGGLE)
    end
end
