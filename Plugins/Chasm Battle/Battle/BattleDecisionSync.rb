# Per-battler decisions that aren't random rolls: command choices, mid-move
# option choices and mid-round switch-ins. Backends record them for the VS
# Recorder and replay them.
module BattleDecisionSync
    # Index 4 of a choice tuple holds the move's priority, which may be set
    # before the tuple is recorded, so the resolution choice uses a fixed slot
    # after it.
    RESOLUTION_CHOICE_INDEX = 5

    # Each query returns nil when the backend has no choice to supply.
    class Backend
        def resolution_choice(battler_index, turn, phase); end
        def record_resolution_choice(battler_index, turn, phase, choice); end

        def switch_choice(battler_index); end
        def record_switch_choice(battler_index, choice); end

        # The index of the option the player picked outside a move's use (see
        # PokeBattle_Battle#pbChooseTriggeredOption). For :confirm in place of a
        # battler index, the player's yes/no answer (see #pbRecordedConfirm there).
        def option_choice(battler_index); end
        def record_option_choice(battler_index, choice); end

        # Asked for each AI-controlled battler in the command phase; a non-nil
        # return replaces running the AI. `phase` is @commandPhasesThisRound + 1,
        # matching resolution_choice's numbering.
        def command_choice(battler_index, turn, phase); end
        def record_command_choice(battler_index, turn, phase, choice); end

        # An option prompt, during a move's use (see PokeBattle_Move#pbChooseOption)
        # or outside one. The block makes the local player's or the AI's pick; a backend may
        # return another in its place.
        def choose_option(_user, _options, _optionNames, _prompt, _replayed_choice, _ai_default_index)
            yield
        end
    end

    # No-op backend for ordinary (non-recorded, non-replayed) battles.
    class LiveBackend < Backend; end

    # VS Recorder recording: appends to the arrays saved with the battle.
    class LogSinkBackend < Backend
        def initialize(recorded_choices:, recorded_switches:, recorded_options:)
            super()
            @recorded_choices = recorded_choices
            @recorded_switches = recorded_switches
            @recorded_options = recorded_options
        end

        def record_resolution_choice(battler_index, turn, phase, choice)
            tuple_list = @recorded_choices[turn][battler_index]
            return if tuple_list.nil? || tuple_list.length < phase
            tuple_list[phase - 1] ||= []
            tuple_list[phase - 1][RESOLUTION_CHOICE_INDEX] = choice
        end

        def record_switch_choice(battler_index, choice)
            (@recorded_switches[battler_index] ||= []).push(choice)
        end

        def record_option_choice(battler_index, choice)
            (@recorded_options[battler_index] ||= []).push(choice)
        end

        # For :UseMove, index 2 holds the move object, which can't be saved;
        # replay restores it from the move index. Move index -1 is a move the
        # battler doesn't know (Struggle, an avatar's fallback move), so its id
        # is kept instead. Other choices keep index 2, which for :UseItem is the
        # item's target. A battler summoned mid-round has no array for the turn
        # until its first choice is recorded.
        def record_command_choice(battler_index, turn, phase, choice)
            clone = choice&.clone
            clone[2] = (clone[1] == -1) ? clone[2].id : nil if clone && clone[0] == :UseMove
            (@recorded_choices[turn][battler_index] ||= [])[phase - 1] = clone
        end
    end

    # VS Recorder replay: reads back from the loaded arrays.
    class LogSourceBackend < Backend
        def initialize(battle:, recorded_choices:, recorded_switches:, recorded_options:)
            super()
            @battle = battle
            @recorded_choices = recorded_choices
            @recorded_switches = recorded_switches
            @recorded_options = recorded_options
        end

        def resolution_choice(battler_index, turn, phase)
            tuple_list = @recorded_choices[turn][battler_index]
            choice = tuple_list.nil? ? nil : tuple_list[phase - 1]
            return nil if choice.nil?
            return choice[RESOLUTION_CHOICE_INDEX]
        end

        def switch_choice(battler_index)
            queue = @recorded_switches[battler_index]
            return choices_ran_out if queue.nil? || queue.empty?
            return queue.shift
        end

        def option_choice(battler_index)
            queue = @recorded_options[battler_index]
            return choices_ran_out if queue.nil? || queue.empty?
            return queue.shift
        end

        # Whether the recording has any battler's choice for this command phase. One cut
        # off during the phase has none, while a battler that ran has a :None choice.
        def phase_recorded?(turn, phase)
            return (@recorded_choices[turn] || []).any? { |tuple_list| tuple_list && tuple_list[phase - 1] }
        end

        def command_choice(battler_index, turn, phase)
            tuple_list = @recorded_choices[turn][battler_index]
            return nil if tuple_list.nil?
            choice = tuple_list[phase - 1]
            return choice unless choice && choice[0] == :UseMove
            choice = choice.clone # The log keeps the move's id, so a replay can be read again
            choice[2] = replayed_move(battler_index, choice)
            return choice
        end

        private

        # An online recording holds every switch and option, so a missing one is where it
        # was cut off. Offline, the AI's options aren't recorded, and no recording is cut off.
        def choices_ran_out
            raise PokeBattle_BattleReplayer::RecordingEndedError if @battle.is_online?
            return nil
        end

        def replayed_move(battler_index, choice)
            return @battle.battlers[battler_index].getMoves[choice[1]] unless choice[1] == -1
            return @battle.struggle if choice[2] == @battle.struggle.id
            return PokeBattle_Move.from_pokemon_move(@battle, Pokemon::Move.new(choice[2]))
        end
    end
end
