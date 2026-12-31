require_relative "../../support/test_helper"

class AIMoveUtilitiesTest < Minitest::Test
    # pbTotalDamageAI

    # Runs pbTotalDamageAI for a move of hits hits, each dealing its entry in damages (the last one
    # repeating). Returns the result and the index asked for with each hit.
    def total_damage(hits, damages, substitute: nil, ignores_substitute: false)
        @moves_built = @moves_built.to_i + 1
        move = make_move(id: :"TESTMOVE#{@moves_built}")
        target = TestBattler.new(index: 1, effects: { Substitute: substitute })
        asked = []
        damage_for_hit = lambda do |*args|
            asked << args.last
            damages[args.last - 1] || damages.last
        end
        result = move.stub(:numberOfHits, hits) do
            move.stub(:ignoresSubstitute?, ignores_substitute) do
                move.stub(:calculateDamageForHitAI, damage_for_hit) { ai_total_damage(move, target) }
            end
        end
        [result, asked]
    end

    # The type isn't read by anything under test, and working it out needs the battle.
    def ai_total_damage(move, target)
        move.stub(:pbCalcTypes, [:NORMAL]) { PokeBattle_AI.allocate.pbTotalDamageAI(move, TestBattler.new, target) }
    end

    def test_each_hit_is_calculated_on_its_own
        assert_equal [[100, false], [1]], total_damage(1, [100, 25])
        assert_equal [[125, false], [1, 2]], total_damage(2, [100, 25])
    end

    def test_a_fractional_hit_count_ends_with_a_partial_hit
        assert_equal [[35, false], [1, 2, 3, 4]], total_damage(3.5, [10])
    end

    def test_a_substitute_takes_hits_until_it_fades
        assert_equal [[55, true], [1, 2]], total_damage(2, [40, 25], substitute: 30)
        assert_equal [[65, false], [1, 2]], total_damage(2, [40, 25], substitute: 100)
    end

    def test_a_move_that_ignores_substitutes_deals_full_damage_through_one
        assert_equal [[65, false], [1, 2]], total_damage(2, [40, 25], substitute: 30, ignores_substitute: true)
    end

    def test_negated_damage_is_none
        target = TestBattler.new(index: 1, effects: { LastGasp: true })

        assert_equal [0, false], ai_total_damage(make_move, target)
    end

    # Fixed damage moves replace the calculation for a hit, so must accept all that the AI passes.
    def test_a_fixed_damage_move_is_worth_its_fixed_damage
        move = make_move(PokeBattle_Move_FixedDamageHalfTargetHP)
        target = TestBattler.new(index: 1, hp: 100, totalhp: 100)

        assert_equal [50, false], move.stub(:numberOfHits, 1) { ai_total_damage(move, target) }
    end
end
