# Per-battler decisions that aren't random rolls: command choices and mid-round
# switch-ins. A backend can supply them in place of the player or the AI.
module BattleDecisionSync
    # Each query returns nil when the backend has no choice to supply.
    class Backend
        def switch_choice(battler_index); end
        def record_switch_choice(battler_index, choice); end

        # Asked for each AI-controlled battler in the command phase; a non-nil
        # return replaces running the AI. `phase` is @commandPhasesThisRound + 1.
        def command_choice(battler_index, turn, phase); end
    end

    # No-op backend for ordinary battles.
    class LiveBackend < Backend; end
end
