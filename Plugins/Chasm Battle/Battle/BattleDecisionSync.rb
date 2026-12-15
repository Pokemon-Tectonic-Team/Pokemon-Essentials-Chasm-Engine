# Per-battler decisions that aren't random rolls: command choices, mid-move
# option choices and mid-round switch-ins. A backend can supply them in place of
# the player or the AI.
module BattleDecisionSync
    # Each query returns nil when the backend has no choice to supply.
    class Backend
        def switch_choice(battler_index); end
        def record_switch_choice(battler_index, choice); end

        # The index of the option the player picked outside a move's use (see
        # PokeBattle_Battle#pbChooseTriggeredOption).
        def option_choice(battler_index); end
        def record_option_choice(battler_index, choice); end

        # Asked for each AI-controlled battler in the command phase; a non-nil
        # return replaces running the AI. `phase` is @commandPhasesThisRound + 1.
        def command_choice(battler_index, turn, phase); end

        # An option prompt, during a move's use (see PokeBattle_Move#pbChooseOption)
        # or outside one. The block makes the local player's or the AI's pick; a backend may
        # return another in its place.
        def choose_option(_user, _options, _optionNames, _prompt, _replayed_choice, _ai_default_index)
            yield
        end
    end

    # No-op backend for ordinary battles.
    class LiveBackend < Backend; end
end
