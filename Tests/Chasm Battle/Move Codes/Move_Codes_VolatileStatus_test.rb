require_relative "../../support/test_helper"

class VolatileStatusMoveCodesTest < Minitest::Test
    # A TestBattler answering the queries Taunt's scoring reads, as given: whether it has a mental
    # block, how many of its moves the AI doesn't know, its kinds of status move, the category of
    # the move it used last round, and whether it is on its first turn. No tribe bonus.
    class TauntBattler < TestBattler
        def initialize(mental_block: false, unknown_moves: 0, status_moves: [], last_category: 0, first_turn: false,
                       **keywords)
            super(**keywords)
            @mental_block = mental_block
            @unknown_moves = unknown_moves
            @status_moves = status_moves
            @last_category = last_category
            @first_turn = first_turn
        end

        def mentalBlockActiveAI? = @mental_block
        def unknownMovesCountAI = @unknown_moves
        def hasStatusMove? = !@status_moves.empty?
        def hasSetupStatusMove? = @status_moves.include?(:setup)
        def lastRoundMoveCategory = @last_category
        def hasUseableStatusHazardMove? = @status_moves.include?(:hazard)
        def hasRecoveryMove? = @status_moves.include?(:recovery)
        def firstTurn? = @first_turn
        def hasTribeBonus?(_tribeID) = false
    end

    # A battle whose AI answers whether the user moves first, as given.
    class TauntBattle < TestBattle
        AI = Struct.new(:moves_first) do
            def userMovesFirst?(_move, _user, _target) = moves_first
        end

        attr_reader :battleAI

        def initialize(moves_first: false)
            super()
            @battleAI = AI.new(moves_first)
        end
    end

    def taunt(category: 2, moves_first: false)
        make_move(PokeBattle_Move_DisableTargetStatusMoves4, battle: TauntBattle.new(moves_first: moves_first),
                                                             category: category, base_damage: category == 2 ? 0 : 60)
    end

    def taunt_score(target, user: TauntBattler.new, move: taunt)
        move.getTargetAffectingEffectScore(user, target)
    end

    def test_a_boss_is_taunted_for_half_as_long
        turns = [false, true].map { |boss| getTauntTurns(TauntBattler.new(boss: boss)) }

        assert_equal [4, 2], turns
    end

    def test_taunt_taunts_its_target_for_four_turns_and_a_boss_for_two
        move = taunt
        targets = [TauntBattler.new, TauntBattler.new(boss: true)]
        targets.each { |target| move.pbEffectAgainstTarget(TauntBattler.new, target) }

        assert_equal [[[:Taunt, 4]], [[:Taunt, 2]]], targets.map(&:applied_effects)
    end

    def test_a_damaging_taunt_taunts_only_as_its_added_effect
        move = taunt(category: 0)
        target = TauntBattler.new
        move.pbEffectAgainstTarget(TauntBattler.new, target)
        move.stub(:pbMoveFailedAromaVeil?, false) { move.pbAdditionalEffect(TauntBattler.new, target) }

        assert_equal [[:Taunt, 4]], target.applied_effects
    end

    def test_taunt_is_worthless_against_a_mental_block_or_no_status_moves
        move = taunt
        targets = [TauntBattler.new(mental_block: true, unknown_moves: 4), TauntBattler.new]
        scores = targets.map { |target| taunt_score(target, move: move) }

        assert_equal [0, 0], scores
    end

    def test_taunting_a_target_with_unknown_moves_scores_its_first_turn_and_lasting_value
        assert_equal 140, taunt_score(TauntBattler.new(unknown_moves: 4)) # 50 + 30 * (4 - 1)
    end

    def test_a_boss_is_worth_taunting_for_fewer_turns
        assert_equal 80, taunt_score(TauntBattler.new(unknown_moves: 4, boss: true)) # 50 + 30 * (2 - 1)
    end

    def test_a_healthy_targets_recovery_only_adds_lasting_value
        assert_equal 75, taunt_score(TauntBattler.new(status_moves: [:recovery], hp: 100, totalhp: 100)) # 25 * 3
    end

    def test_setup_already_used_last_round_adds_nothing
        assert_equal 0, taunt_score(TauntBattler.new(status_moves: [:setup], last_category: 0))
    end

    def test_moving_first_doubles_the_first_turn_value_and_more_on_the_users_first_turn
        move = taunt(moves_first: true)
        target = TauntBattler.new(unknown_moves: 4, boss: true)
        scores = [false, true].map do |first_turn|
            taunt_score(target, user: TauntBattler.new(first_turn: first_turn), move: move)
        end

        assert_equal [130, 160], scores # 50 * 2 + 30, 50 * 2 * 1.3 + 30
    end

    def test_taunt_never_scores_above_a_kill
        target = TauntBattler.new(unknown_moves: 4, status_moves: %i[setup hazard recovery], last_category: 2,
                                  hp: 50, totalhp: 100)

        assert_equal 220, taunt_score(target, user: TauntBattler.new(first_turn: true), move: taunt(moves_first: true))
    end
end
