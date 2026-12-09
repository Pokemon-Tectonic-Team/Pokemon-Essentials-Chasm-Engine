require_relative "../../support/test_helper"

class TwoTurnMoveCodesTest < Minitest::Test
    # A TestBattle that shows a move's use message as the game's pbDisplayBrief does.
    class FocusTestBattle < TestBattle
        def pbDisplayBrief(msg) = pbDisplay(msg)
    end

    # A TestBattler whose potential attackers are the ones given.
    class FocusTestBattler < TestBattler
        def initialize(attackers: [], **keywords)
            super(**keywords)
            @attackers = attackers
        end

        def eachPotentialAttacker(_categoryOnly = -1, &)
            @attackers.each(&)
        end
    end

    # Each focus move, with the effect it tracks and the message it fails with for a user named Test.
    FOCUS_MOVES = {
        PokeBattle_Move_FocusPunch => [:FocusPunch, "Test lost its focus and couldn't move!"],
        PokeBattle_Move_FaultStress => [:FaultStress, "Test's stress broke too early!"],
    }.freeze

    # The move of move_class, with its battle. Its id is its class's (:FAULTSTRESS), so one test can
    # build each class once.
    def focus_move(move_class)
        battle = FocusTestBattle.new
        id = move_class.name.delete_prefix("PokeBattle_Move_").upcase.to_sym
        [make_move(move_class, battle: battle, id: id), battle]
    end

    # A user tracking effect that lost hp_lost HP this round.
    def focusing_user(effect, hp_lost: 10, substitute: false, **keywords)
        user = FocusTestBattler.new(effects: { effect => true }, **keywords)
        user.lastHPLost = hp_lost
        user.damageState.substitute = substitute
        user
    end

    def test_charging_applies_each_moves_own_tracking_effect
        FOCUS_MOVES.each do |move_class, (effect, _message)|
            user = TestBattler.new
            focus_move(move_class).first.pbDisplayChargeMessage(user)

            assert_equal [[effect, nil]], user.applied_effects, move_class.name
        end
    end

    def test_a_user_hit_while_focusing_fails_with_the_moves_own_message
        FOCUS_MOVES.each do |move_class, (effect, message)|
            move, battle = focus_move(move_class)

            failed = move.pbMoveFailed?(focusing_user(effect), [], true)

            assert_equal [true, [message]], [failed, battle.messages], move_class.name
        end
    end

    def test_a_lost_focus_fails_silently_without_show_message
        move, battle = focus_move(PokeBattle_Move_FaultStress)

        assert move.pbMoveFailed?(focusing_user(:FaultStress), [], false)
        assert_empty battle.messages
    end

    def test_focus_holds_when_unhit_hit_through_a_substitute_or_not_tracking
        move = focus_move(PokeBattle_Move_FaultStress).first

        refute move.pbMoveFailed?(focusing_user(:FaultStress, hp_lost: 0), [], true)
        refute move.pbMoveFailed?(focusing_user(:FaultStress, substitute: true), [], true)
        refute move.pbMoveFailed?(focusing_user(:FocusPunch), [], true), "Focus Punch's effect doesn't track Fault Stress"
    end

    def test_the_use_message_shows_only_while_focus_holds
        move, battle = focus_move(PokeBattle_Move_FaultStress)
        move.pbDisplayUseMessage(focusing_user(:FaultStress), [])
        move.pbDisplayUseMessage(focusing_user(:FaultStress, hp_lost: 0), [])

        assert_equal ["Test used Faultstress!"], battle.messages
    end

    def test_ai_expects_failure_only_with_an_attacker_and_no_substitute
        move = focus_move(PokeBattle_Move_FaultStress).first
        attacker = TestBattler.new

        assert move.pbMoveFailedAI?(FocusTestBattler.new(attackers: [attacker]), [])
        refute move.pbMoveFailedAI?(FocusTestBattler.new, [])
        refute move.pbMoveFailedAI?(FocusTestBattler.new(attackers: [attacker], effects: { Substitute: 1 }), [])
    end
end
