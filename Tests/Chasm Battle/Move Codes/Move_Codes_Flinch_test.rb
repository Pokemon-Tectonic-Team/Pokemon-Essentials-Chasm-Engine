require_relative "../../support/test_helper"

# The AI's score for Split the Sky: the Speed drop's, plus the flinch's weighted by its chance. It
# has no battle, so a roll would raise.
class MoveCodesFlinchTest < Minitest::Test
    # The move with the chance, and whether random effects apply, as given, and records how it asked.
    class ChancedMove < PokeBattle_Move_FlinchTargetLowerTargetSpd1
        attr_accessor :chance, :applies
        attr_reader :asked

        def pbAdditionalEffectChance(_user, _target, _effectChance = 0, aiCheck = false, _aiContext = nil)
            (@asked ||= []).push([:chance, aiCheck])
            @chance
        end

        def canApplyRandomAddedEffects?(_user, _target, _chance, showMessages = false, aiCheck = false)
            (@asked ||= []).push([:applies, showMessages, aiCheck])
            @applies
        end

        def getMultiStatDownEffectScore(_stats, _user, _target) = 20
        def getFlinchingEffectScore(baseScore, _user, _target, _move) = baseScore
    end

    # Base power 80 at level 40 gives a flinch score of 20.
    def score(chance:, applies: true)
        @move = make_move(ChancedMove, base_damage: 80)
        @move.chance = chance
        @move.applies = applies
        @move.getTargetAffectingEffectScore(TestBattler.new(level: 40), TestBattler.new)
    end

    def test_the_flinch_is_weighted_by_its_chance
        assert_in_delta 30, score(chance: 50)
    end

    def test_a_chance_over_100_counts_as_certain
        assert_in_delta 40, score(chance: 200)
    end

    def test_a_blocked_flinch_adds_nothing
        assert_in_delta 20, score(chance: 50, applies: false)
    end

    # Outside an AI check, asking consumes a Luck Herb, and shows messages.
    def test_it_asks_as_the_ai_and_shows_no_messages
        score(chance: 50)

        assert_equal [[:chance, true], [:applies, false, true]], @move.asked
    end
end
