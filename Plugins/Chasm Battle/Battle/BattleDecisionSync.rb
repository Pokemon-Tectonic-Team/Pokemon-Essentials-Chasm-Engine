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
        # PokeBattle_Battle#pbChooseTriggeredOption).
        def option_choice(battler_index); end
        def record_option_choice(battler_index, choice); end

        # Asked for each AI-controlled battler in the command phase; a non-nil
        # return replaces running the AI. `phase` is @commandPhasesThisRound + 1,
        # matching resolution_choice's numbering.
        def command_choice(battler_index, turn, phase); end
        def record_command_choice(battler_index, turn, phase, choice); end

        # An option prompt, during a move's use or outside one. Only a network peer needs to intercept
        # it; other backends run the caller's default.
        def choose_option(_user, _options, _optionNames, _prompt, _replayed_choice, _ai_default_index)
            yield
        end
    end

    # No-op backend for ordinary (non-recorded, non-replayed) battles.
    class LiveBackend < Backend; end

    # VS Recorder record pass - appends into the arrays that get Marshal-dumped to disk.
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

        # For :UseMove, index 2 holds the move object, which isn't Marshal-safe;
        # replay restores it from the move index. Other choices keep index 2,
        # which for :UseItem is the item's target. A battler summoned mid-round
        # has no array for the turn until its first choice is recorded.
        def record_command_choice(battler_index, turn, phase, choice)
            clone = choice&.clone
            clone[2] = nil if clone && clone[0] == :UseMove
            (@recorded_choices[turn][battler_index] ||= [])[phase - 1] = clone
        end
    end

    # VS Recorder replay pass - reads back from the loaded arrays.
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
            return nil if queue.nil? || queue.empty?
            return queue.shift
        end

        def option_choice(battler_index)
            return @recorded_options[battler_index]&.shift
        end

        def command_choice(battler_index, turn, phase)
            tuple_list = @recorded_choices[turn][battler_index]
            return nil if tuple_list.nil?
            choice = tuple_list[phase - 1]
            if choice && choice[0] == :UseMove
                choice[2] = (choice[1] == -1) ? @battle.struggle : @battle.battlers[battler_index].getMoves[choice[1]]
            end
            return choice
        end
    end

    # Cable Club - keeps two live networked peers in lockstep. Both clients run
    # the same battle simulation, so a decision point is reached identically on
    # both sides; the only question is which side's is the "real" human choice
    # (send it) versus which side is waiting on the other's (receive it).
    class NetworkPeerBackend < Backend
        def initialize(battle)
            super()
            @battle = battle
        end

        # Mid-round replacement Pokémon. Player-owned: compute locally (the
        # generic nil return here falls through to pbSwitchInBetween's own live
        # computation), then send. Not player-owned: block until the opponent's
        # client reports its choice, short-circuiting the local computation.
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
        # PokeBattle_CableClub#pbCommandPhase runs pbCommandPhaseLoop(true) first.
        # It then writes the opponent's choices straight into @battle.choices,
        # returning the one for the battler asked about. Earlier calls return nil.
        def command_choice(battler_index, _turn, _phase)
            their_indices = @battle.pbGetOpposingIndicesInOrder(0).reverse
            return nil unless battler_index == their_indices.last
            # Ascending, so both clients match choices to battlers, including 2v1 after an avatar summon.
            our_indices = @battle.pbGetOpposingIndicesInOrder(1).sort
            # TODO: patch this up to be index agnostic.
            # Would work fine if restricted to single/double battles
            target_order = CableClub.pokemon_target_order(@battle.client_id)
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
                    # -1 invokes the RNG, out of order (somehow?!) which causes desync.
                    # But this is a single battle, so the only possible choice is the foe.
                    if @battle.singleBattle? && @battle.choices[our_index][3] == -1
                        @battle.choices[our_index][3] = their_indices[0]
                    end
                    our_target = @battle.choices[our_index][3]
                    their_target = begin
                        target_order[our_target]
                    rescue StandardError
                        our_target
                    end
                    writer.int(their_target)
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
end
