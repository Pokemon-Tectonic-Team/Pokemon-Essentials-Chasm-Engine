# Per-battler decisions that aren't random rolls: command choices, mid-move
# option choices and mid-round switch-ins. Backends record them (VS Recorder),
# replay them, or exchange them with a network peer (Cable Club).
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

        # An option prompt, during a move's use or outside one. Only a network peer's
        # pick, live or replayed, replaces the caller's default.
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

        # For :UseMove, index 2 holds the move object, and recordings are plain
        # data; replay restores it from the move index. Move index -1 is a move
        # the battler doesn't know (Struggle, an avatar's fallback move), so its
        # id is kept instead. Other choices keep index 2, which for :UseItem is
        # the item's target. A battler summoned mid-round has no array for the
        # turn until its first choice is recorded.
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

        # An option recorded for a battler the player doesn't own is a Cable Club
        # peer's pick (see TeeBackend#choose_option). The default would treat that
        # battler as AI. The default replays the player's own picks.
        def choose_option(user, options, _optionNames, _prompt, _replayed_choice, _ai_default_index)
            return yield if user.pbOwnedByPlayer?
            chosenIndex = option_choice(user.index)
            return yield if chosenIndex.nil?
            return options[chosenIndex]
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

    # Cable Club: keeps two networked peers in lockstep. Both clients run the same
    # battle, so both reach each decision; the battler's owner makes it and sends
    # it, and the other client waits to receive it.
    class NetworkPeerBackend < Backend
        def initialize(battle)
            super()
            @battle = battle
        end

        # A replacement Pokémon. For our own battler, nil lets pbSwitchInBetween
        # prompt for the choice, which record_switch_choice then sends. For the
        # opponent's, waits for their client's choice.
        def switch_choice(battler_index)
            return nil if @battle.pbOwnedByPlayer?(battler_index)
            result = nil
            @battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
                case type
                when :switch
                    @battle.pbCheckRngCalls(record)
                    result = record.int
                    true
                else
                    raise CableClub::DesyncError, "Unknown message: #{type}"
                end
            end
            return result
        end

        def record_switch_choice(battler_index, choice)
            return unless @battle.pbOwnedByPlayer?(battler_index)
            @battle.pbSendBattleMessage(:switch) { |writer| writer.int(choice) }
        end

        # The default treats any battler the local player doesn't own as AI.
        # Online, that battler is the opponent's, so wait for their client's
        # choice instead. For our own, prompt as usual and send the choice.
        def choose_option(user, options, _optionNames, _prompt, _replayed_choice, _ai_default_index)
            unless user.pbOwnedByPlayer?
                chosenIndex = nil
                @battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
                    case type
                    when :resolution_choice
                        @battle.pbCheckRngCalls(record)
                        chosenIndex = record.int
                        true
                    else
                        raise CableClub::DesyncError, "Unknown message: #{type}"
                    end
                end
                return options[chosenIndex]
            end
            chosen = yield
            @battle.pbSendBattleMessage(:resolution_choice) { |writer| writer.int(options.index(chosen)) }
            return chosen
        end

        # Choices are exchanged in one batch per command phase. Only the call for
        # the last of the opponent's battlers does any networking: it sends all of
        # our battlers' choices, which the player has already picked because
        # PokeBattle_CableClub's command phases run pbCommandPhaseLoop(true) first.
        # It then writes the opponent's choices straight into @battle.choices,
        # returning the one for the battler asked about. Earlier calls return nil.
        def command_choice(battler_index, _turn, _phase)
            their_indices = @battle.sideIndices(1)
            return nil unless battler_index == their_indices.last
            our_indices = @battle.sideIndices(0)
            @battle.pbSendBattleMessage(:battle_data) do |writer|
                writer.sym(:mechanic)
                mega = @battle.megaEvolution[0][0]
                mega ^= 1 if mega >= 0
                writer.int(mega)
                our_indices.each do |our_index|
                    writer.sym(:choice)
                    writer.sym(@battle.choices[our_index][0])
                    writer.int(@battle.choices[our_index][1])
                    move = !@battle.choices[our_index][2].nil?
                    writer.nil_or(:bool, move)
                    # -1 means no target was picked, for which pbFindTargets takes a
                    # random foe. In a single battle, name the only foe instead.
                    if @battle.singleBattle? && @battle.choices[our_index][3] == -1
                        @battle.choices[our_index][3] = their_indices[0]
                    end
                    writer.int(CableClub.peer_index(@battle.choices[our_index][3]))
                end
            end
            remaining = their_indices.dup
            result = nil
            @battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
                case type
                when :battle_data
                    @battle.pbCheckRngCalls(record)
                    loop do
                        case (t = record.sym)
                        when :mechanic
                            @battle.megaEvolution[1][0] = record.int
                        when :choice
                            their_index = remaining.shift
                            partner_pkmn = @battle.battlers[their_index]
                            sym = record.sym
                            idx = record.int
                            move = record.nil_or(:bool)
                            move = (idx < 0) ? @battle.struggle : partner_pkmn.getMoves[idx] if move
                            target = record.int
                            choice = [sym, idx, move, target]
                            if their_index == battler_index
                                result = choice
                            else
                                @battle.choices[their_index] = choice
                            end
                            break if remaining.empty?
                        else
                            raise CableClub::DesyncError, "Unknown message: #{t}"
                        end
                    end
                    true
                else
                    raise CableClub::DesyncError, "Unknown message: #{type}"
                end
            end
            return result
        end
    end

    # Cable Club recording: `primary` (the network peer) makes or receives each
    # decision, and `sink`, a LogSinkBackend, records it as VS Recorder would.
    class TeeBackend < Backend
        def initialize(primary:, sink:)
            super()
            @primary = primary
            @sink = sink
        end

        def resolution_choice(battler_index, turn, phase)
            return @primary.resolution_choice(battler_index, turn, phase)
        end

        def record_resolution_choice(battler_index, turn, phase, choice)
            @primary.record_resolution_choice(battler_index, turn, phase, choice)
            @sink.record_resolution_choice(battler_index, turn, phase, choice)
        end

        # A switch the peer sent skips record_switch_choice, so it is recorded here.
        def switch_choice(battler_index)
            choice = @primary.switch_choice(battler_index)
            @sink.record_switch_choice(battler_index, choice) unless choice.nil?
            return choice
        end

        def record_switch_choice(battler_index, choice)
            @primary.record_switch_choice(battler_index, choice)
            @sink.record_switch_choice(battler_index, choice)
        end

        def option_choice(battler_index)
            return @primary.option_choice(battler_index)
        end

        def record_option_choice(battler_index, choice)
            @primary.record_option_choice(battler_index, choice)
            @sink.record_option_choice(battler_index, choice)
        end

        # The peer's choices reach @battle.choices outside this call, so the
        # battle records each phase's choices through record_command_choice.
        def command_choice(battler_index, turn, phase)
            return @primary.command_choice(battler_index, turn, phase)
        end

        def record_command_choice(battler_index, turn, phase, choice)
            @primary.record_command_choice(battler_index, turn, phase, choice)
            @sink.record_command_choice(battler_index, turn, phase, choice)
        end

        # An option the peer sent skips the caller's default, so it is recorded
        # here, among the battler's option choices. The VS Recorder records
        # those only for the player's battlers, so a replay that finds one for
        # another battler knows it came from the peer.
        def choose_option(user, options, optionNames, prompt, replayed_choice, ai_default_index)
            ran_default = false
            chosen = @primary.choose_option(user, options, optionNames, prompt, replayed_choice, ai_default_index) do
                ran_default = true
                yield
            end
            @sink.record_option_choice(user.index, options.index(chosen)) unless ran_default
            return chosen
        end
    end
end
