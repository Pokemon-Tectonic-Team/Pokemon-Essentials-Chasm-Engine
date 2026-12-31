require_relative "../../support/test_helper"

class MoveUsageTest < Minitest::Test
    # A target at index 1 with the given choice; the move's battle holds choices for both indexes.
    def setup_target(choice, id: :TESTMOVE, **battler)
        target = TestBattler.new(index: 1, name: "Target", **battler)
        battle = TestBattle.new(battlers: [target], choices: [[:UseMove, 0, :chosen_move], choice])
        [make_move(battle: battle, id: id), target, battle]
    end

    # pbMoveFailedTargetAlreadyMoved?

    def test_a_target_that_chose_a_move_and_has_not_moved_passes
        move, target, battle = setup_target([:UseMove, 0, :chosen_move])

        refute move.pbMoveFailedTargetAlreadyMoved?(target)
        assert_empty battle.messages
    end

    def test_a_target_that_chose_shift_and_has_not_moved_passes
        move, target, battle = setup_target([:Shift, 0, nil])

        refute move.pbMoveFailedTargetAlreadyMoved?(target)
        assert_empty battle.messages
    end

    def test_a_target_that_chose_something_else_fails_with_a_message
        [:SwitchOut, :UseItem, :Run].each do |choice|
            move, target, battle = setup_target([choice, 0, nil], id: choice)

            assert move.pbMoveFailedTargetAlreadyMoved?(target), "choice #{choice}"
            assert_equal ["But it failed, since Target didn't choose to use a move!"], battle.messages, "choice #{choice}"
        end
    end

    def test_a_target_that_already_moved_fails_with_a_message
        move, target, battle = setup_target([:UseMove, 0, :chosen_move], moved: true)

        assert move.pbMoveFailedTargetAlreadyMoved?(target)
        assert_equal ["But it failed, since Target already moved this turn!"], battle.messages
    end

    def test_a_target_that_already_moved_after_choosing_shift_fails
        move, target, battle = setup_target([:Shift, 0, nil], moved: true)

        assert move.pbMoveFailedTargetAlreadyMoved?(target)
        assert_equal ["But it failed, since Target already moved this turn!"], battle.messages
    end

    def test_a_target_that_chose_something_else_and_already_moved_gets_the_choice_message_only
        move, target, battle = setup_target([:SwitchOut, 2, nil], moved: true)

        assert move.pbMoveFailedTargetAlreadyMoved?(target)
        assert_equal ["But it failed, since Target didn't choose to use a move!"], battle.messages
    end

    def test_failures_display_nothing_when_show_message_is_false
        [[[:SwitchOut, 2, nil], {}], [[:UseMove, 0, :chosen_move], { moved: true }]].each_with_index do |(choice, battler), i|
            move, target, battle = setup_target(choice, id: :"MOVE#{i}", **battler)

            assert move.pbMoveFailedTargetAlreadyMoved?(target, false), "choice #{choice}"
            assert_empty battle.messages, "choice #{choice}"
        end
    end

    def test_a_passing_target_returns_false_when_show_message_is_false
        move, target, battle = setup_target([:UseMove, 0, :chosen_move])

        refute move.pbMoveFailedTargetAlreadyMoved?(target, false)
        assert_empty battle.messages
    end

    # pbImmunityByAbility

    # A battle with no Mold Breaker, before any foretold move lands.
    class ForetoldBattle < TestBattle
        def moldBreaker = false
        def foretoldMove = false
    end

    # A target on the ground, alone on its side, whose abilities all apply.
    class GroundedTarget < TestBattler
        def semiInvulnerable? = false
        def eachAbilityShouldApply(_aiCheck, &) = @abilities.each(&)
        def eachAlly; end
    end

    def immune_by_ability?(move_class)
        BattleHandlers::MoveImmunityTargetAbility.add(:IMMUNE, proc { |*| true })
        battle = ForetoldBattle.new
        move = make_move(move_class, battle: battle)
        move.pbImmunityByAbility(TestBattler.new, GroundedTarget.new(abilities: [:IMMUNE]), false)
    end

    def test_an_immunity_ability_stops_a_move
        assert immune_by_ability?(PokeBattle_Move)
    end

    # The setting-up turn deals no damage, so there is nothing to be immune to.
    def test_an_immunity_ability_lets_a_foretold_move_set_up
        refute immune_by_ability?(PokeBattle_ForetoldMove)
    end
end
