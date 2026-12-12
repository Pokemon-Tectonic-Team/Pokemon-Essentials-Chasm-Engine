class PokeBattle_Battle
    attr_reader :client_id

    def is_online?
        return !@client_id.nil?
    end
end

# Where an online battle's rolls and choices come in a different order from an offline
# one's. Shared with the replay of an online battle, which must take them in that order.
module PokeBattle_OnlineOrder
    # Both clients go through the battlers in the same order, so their rolls match. Only
    # the order differs: @battlers itself keeps its indices, which targets are given by.
    def pbSyncedBattlerIndices
        return CableClub.pokemon_order(@client_id).first(maxBattlerIndex + 1)
    end

    def pbCanShowCommands?(idxBattler)
        return true if idxBattler == sideIndices(1).last
        return super
    end

    # The battler indices of a side's slots, ascending: 0, 2, 4 for side 0. Each of
    # a client's battlers is at the same place in this list on the peer's other side.
    def sideIndices(side)
        return Array.new(pbSideSize(side)) { |i| (i * 2) + side }
    end

    # avoid unnecessary checks and check in same order
    def pbEORSwitch(favorDraws = false)
        return if @decision > 0 && !favorDraws
        return if @decision == 5 && favorDraws
        pbJudge
        return if @decision > 0
        # Check through each fainted battler to see if that spot can be filled.
        switched = []
        loop do
            switched.clear
            # check in same order
            pbSyncedBattlerIndices.map { |i| @battlers[i] }.each do |b|
                next if !b || !b.fainted?
                idxBattler = b.index
                next if !pbCanChooseNonActive?(idxBattler)
                if pbOwnedByPlayer?(idxBattler)
                    idxPlayerPartyNew = pbGetReplacementPokemonIndex(idxBattler) # Owner chooses
                    pbRecallAndReplace(idxBattler, idxPlayerPartyNew)
                else # Opponent/ally is switching in
                    idxPartyNew = pbSwitchInBetween(idxBattler)
                    pbRecallAndReplace(idxBattler, idxPartyNew)
                end
                switched.push(idxBattler)
            end
            break if switched.empty?
            pbPriority(true).each do |b|
                b.pbEffectsOnSwitchIn(true) if switched.include?(b.index)
            end
        end
    end

    # The opponent can't be predicted online, so this names no target and takes no
    # roll, unlike the base method, which samples one.
    def investigatorAlerts
        return unless pbCheckGlobalAbility(:INVESTIGATOR)
        # Each of the player's pokemon (or NPC allies)
        eachSameSideBattler do |b|
            next unless b.hasActiveAbility?(:INVESTIGATOR)
            hasTarget = false
            b.eachOpposing { |_bOpp| hasTarget = true }
            next unless hasTarget
            pbShowAbilitySplash(b, :INVESTIGATOR)
            pbDisplay(_INTL("{1} cannot get a read on the opposing team!", b.pbThis))
            pbHideAbilitySplash(b)
        end
    end
end

class PokeBattle_CableClub < PokeBattle_Battle
    include PokeBattle_BattleRandomSync
    include PokeBattle_ChoiceLog
    include PokeBattle_RecordingFile
    include PokeBattle_OnlineOrder

    # How many random values to ask the server for at the start of the battle, and
    # at least how many whenever a roll finds none buffered.
    RANDOM_BATCH_SIZE = 64

    attr_reader :connection
    attr_reader :rngCalls
    # The opponent's full team-preview roster (nil if team preview was off), so the Poké X-Ray's
    # notes can list previewed Pokémon the opponent never sent out, marking them "Not Brought"
    # once the pick cap is reached.
    attr_reader :previewed_opponent_party
    # What a VS Recorder recording holds of the battle's decisions and rolls.
    attr_reader :recorded_choices, :recorded_switches, :recorded_options, :random

    def initialize(connection, client_id, scene, player_party, opponent_party, opponent, previewed_opponent_party: nil, opponent_standby_party: nil)
        @connection = connection
        @client_id = client_id
        @previewed_opponent_party = previewed_opponent_party
        # Disable custom backsprite feature because overriding the player Trainer messes with Tribes
        # online_back_check = GameData::TrainerType.player_back_sprite_filename($Trainer.online_trainer_type)
        # if online_back_check
        #   player = NPCTrainer.new($Trainer.name, $Trainer.online_trainer_type)
        # else
        #   player = NPCTrainer.new($Trainer.name, $Trainer.trainertype)
        # end
        player = $Trainer
        opponent.party = opponent_party
        # Tribes (TribalBonus.rb) count everyone a trainer brought, not just those picked for this
        # battle (e.g. Pick 4 formats), so each side's standby_party is its whole roster. The player's
        # party already is, as only opponent.party is set to the picked Pokémon.
        player.standby_party = player.party
        opponent.standby_party = opponent_standby_party || opponent_party
        super(scene, player_party, opponent_party, [player], [opponent])
        @battleAI = PokeBattle_CableClub_AI.new(self)
        startRecording
        @random_batch_pending = false
        @rngCalls = 0
        connection.begin_battle
        request_random_batch(RANDOM_BATCH_SIZE)
        # Diagnostics for desyncs. Buffered in memory, and only written to disk if a desync is
        # detected, or on battle end in Debug mode.
        @desyncLogLines = []
        @desyncLogLines << "=== Cable Club Desync Log ==="
        @desyncLogLines << "Context: Battle (includes RNG diagnostics)"
        @desyncLogLines << "Client ID: #{client_id}"
        @desyncLogLines << "Player: #{$Trainer.name}"
        @desyncLogLines << "Opponent: #{opponent.name}"
        @desyncLogLines << "Started: #{Time.now}"
        @desyncLogLines << ("=" * 40)
        @desyncLogFilename = nil
    end

    # The relay server generates the random values and sends both peers the same
    # ones, so neither client can dictate rolls to the other. Each roll and
    # decision is also recorded, as the VS Recorder records them.
    def startRecording
        @type = 1 # A trainer battle
        @recorded_choices = []
        @recorded_switches = {}
        @recorded_options = {}
        @random = []
        @random_source = BattleRandomSource.new(mode: :network_replay, log: [], rolls: @random)
        sink = BattleDecisionSync::LogSinkBackend.new(recorded_choices: @recorded_choices, recorded_switches: @recorded_switches,
                                                      recorded_options: @recorded_options)
        @decision_sync = BattleDecisionSync::TeeBackend.new(primary: BattleDecisionSync::NetworkPeerBackend.new(self), sink: sink)
    end

    # Swaps the base method's order: the player chooses first, then the opponent's choices
    # are received.
    def pbCommandPhase
        beginRecordedTurn
        pbCommandPhaseChoices
        recordChoices
    end

    def pbCommandPhaseChoices
        @scene.pbBeginCommandPhase

        resetPhaseChoices

        preSelectionAlerts

        investigatorAlerts

        # Turn skipped due to ambush
        if @turnCount == 0 && @foeAmbushing
            announceFoeAmbush
        else
            pbCommandPhaseLoop(true) # Player chooses their actions
        end

        # Turn skipped due to ambush
        if @turnCount == 0 && @playerAmbushing
            announcePlayerAmbush
        else
            # Sends the player's choices and receives the opponent's
            pbCommandPhaseLoop(false)
        end

        return if @decision != 0 # Battle ended, stop choosing actions

        triggerAllChoicesDialogue
    end

    # The player first here too: the foes' loop sends the player's choices.
    def pbExtraCommandPhase
        @scene.pbBeginCommandPhase
        resetPhaseChoices
        pbCommandPhaseLoop(true)
        pbCommandPhaseLoop(false)
        recordChoices
    end

    # PokeBattle_BattleRandomSync hook: counts the roll for pbCheckRngCalls and
    # records diagnostics about it for the desync log.
    def pbLogRandomRoll(result)
        @rngCalls += 1
        # Capture the stack trace, filtering to only battle-relevant frames
        trace = caller.select { |frame| frame.include?("Chasm") || frame.include?("Cable Club") }
        lines = []
        lines << "--- RNG Call ##{@rngCalls} ---"
        lines << "Turn: #{@turnCount || 'pre-battle'}"
        lines << "roll => #{result}"
        # Battler state snapshot
        @battlers.each_with_index do |b, i|
            next unless b
            name = b.pbThis.encode("UTF-8", invalid: :replace, undef: :replace, replace: "?")
            lines << "  Battler[#{i}]: #{name} (#{b.species}) HP=#{b.hp}/#{b.totalhp} Status=#{b.status} Fainted=#{b.fainted?}"
        end
        # Stack trace
        lines << "Stack:"
        trace.each { |frame| lines << "  #{frame}" }
        lines << ""
        @desyncLogLines.concat(lines)
        echoln("RNG calls this battle: #{rngCalls}")
    end

    # PokeBattle_BattleRandomSync hook: blocks until `count` values are buffered
    # ahead of the cursor, requesting batches from the server until there are.
    def pbEnsureRandomAvailable(count)
        return if @random_source.buffered_ahead >= count
        pbWaitForMessage(until_condition: lambda {
            if !@random_batch_pending && @random_source.buffered_ahead < count
                request_random_batch([count - @random_source.buffered_ahead, RANDOM_BATCH_SIZE].max)
            end
            @random_source.buffered_ahead >= count
        })
    end

    # Asks for `count` more raw random values, unless a request is outstanding.
    # The request names the battle and the total wanted in it, so the server can
    # tell when the peer's request has already covered it.
    def request_random_batch(count)
        return if @random_batch_pending
        @random_batch_pending = true
        @connection.send do |writer|
            writer.sym(:request_random)
            writer.int(@connection.battle_number)
            writer.int(@random_source.log.length + count)
        end
    end

    # Appends the raw values the connection has received for this battle to the
    # random source's log.
    def receive_random_values
        values = @connection.take_random_values
        return if values.empty?
        @random_source.log.concat(values)
        @random_batch_pending = false
    end

    # Sends a message that both clients reach at the same point of the battle. The
    # sender's count of random rolls follows its symbol, so the receiver can detect
    # a missed or extra roll, which would shift every later one: the random stream
    # never resyncs. Not for :forfeit, which can be sent while the counts differ.
    def pbSendBattleMessage(sym)
        @connection.send do |writer|
            writer.sym(sym)
            writer.int(@rngCalls)
            yield writer if block_given?
        end
    end

    # Reads the roll count off a message pbSendBattleMessage sent, and raises if it
    # differs from ours. Call after reading its symbol and before its payload.
    def pbCheckRngCalls(record)
        their_calls = record.int
        return if their_calls == @rngCalls
        raise CableClub::DesyncError, "RNG call count mismatch: local=#{@rngCalls}, remote=#{their_calls}"
    end

    # Runs the game and the connection until `until_condition` returns true (checked
    # each frame) or the block returns truthy for a received message. Handles
    # :forfeit, which can arrive at any wait, and takes in the random values the
    # connection holds for this battle. Other messages go to the block, which raises
    # CableClub::DesyncError for one it doesn't expect; with no block, any raises.
    #
    # `status_text` shows an animated "status_text..." message window. Leave it nil
    # for a wait that can come mid-animation, as a roll can, since the window would
    # replace what is on screen.
    def pbWaitForMessage(status_text: nil, until_condition: nil)
        frame = 0
        if status_text
            @scene.pbShowWindow(PokeBattle_Scene::MESSAGE_BOX)
            cw = @scene.sprites["messageWindow"]
            cw.letterbyletter = false
        end
        begin
            loop do
                frame += 1
                if status_text
                    cw.text = _INTL(status_text + ("." * (1 + ((frame / 8) % 3))))
                    @scene.pbFrameUpdate(cw)
                end
                Graphics.update
                Input.update
                raise Connection::Disconnected, "disconnected" if Input.trigger?(Input::BACK) && pbConfirmMessageSerious("Would you like to disconnect?")
                done = false
                @connection.update do |record|
                    case (type = record.sym)
                    when :forfeit
                        pbSEPlay("Battle flee")
                        pbDisplay(_INTL("{1} forfeited the match!", @opponent[0].full_name))
                        @decision = 1
                        pbAbort
                    else
                        raise CableClub::DesyncError, "Unknown message: #{type}" unless block_given?
                        done = yield(type, record)
                    end
                end
                receive_random_values
                done ||= until_condition.call if until_condition
                break if done
            end
        ensure
            cw.letterbyletter = true if status_text
        end
    end

    # Writes the buffered desync log to disk, unless it was already written.
    def pbWriteDesyncLog(footer)
        return @desyncLogFilename if @desyncLogFilename
        makeFolder("Analysis")
        timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
        @desyncLogFilename = "Analysis/desync_log_client#{@client_id}_#{timestamp}.txt"
        File.open(@desyncLogFilename, "w:UTF-8") do |f|
            @desyncLogLines.each { |line| f.puts(line) }
            footer.each { |line| f.puts(line) }
        end
        return @desyncLogFilename
    end

    # Writes the desync log to disk after a desync, so it can be attached to a bug
    # report. The backtrace goes in the log, as pbPrintException would block on a dialog.
    def pbDumpDesyncLog(error)
        footer = [
            "=== Desync Detected ===",
            "Error: #{error.message}",
            "Total RNG calls: #{@rngCalls}",
            "Ended: #{Time.now}",
            "Backtrace:"
        ]
        footer.concat((error.backtrace || []).map { |line| "  #{line}" })
        pbWriteDesyncLog(footer)
    end

    def dispose
        if $DEBUG
            pbWriteDesyncLog([
                                 "=== Battle Ended ===",
                                 "Total RNG calls: #{@rngCalls}",
                                 "Decision: #{@decision}",
                                 "Ended: #{Time.now}"
                             ])
        end
        super
    end

    def pbRun(idxPokemon, duringBattle = false)
        ret = super
        if ret == 1
            @connection.send do |writer|
                writer.sym(:forfeit)
            end
            @connection.discard(1)
        end
        return ret
    end
end

class PokeBattle_CableClub_AI < PokeBattle_AI
    # Chooses only for the player's own battlers, which reach this under AutoPilot or
    # @controlPlayer. The opponent's choices arrive through
    # NetworkPeerBackend#command_choice, at the last of their battlers; it has none for
    # their others, which reach this first.
    def pbDefaultChooseEnemyCommand(index)
        return unless @battle.pbOwnedByPlayer?(index)
        # Online, a battler with no move this extra phase still reaches the AI; like the
        # player's, it keeps the choice :None.
        return if @battle.commandPhasesThisRound > @battle.battlers[index].extraMovesPerTurn
        # The player's battlers choose before the foes' loop, which clears these offline
        resetPrecalculations
        super
    end

    def pbDefaultChooseNewEnemy(_index, _party)
        raise "Expected this to be unused."
    end
end

#===============================================================================
# This move permanently turns into the last move used by the target. (Sketch)
#===============================================================================
class PokeBattle_Move_ReplaceMoveWithTargetLastMoveUsed
    alias _cc_pbMoveFailed? pbMoveFailed?
    def pbMoveFailed?(user, targets, show_message)
        if CableClub::DISABLE_SKETCH_ONLINE && !@battle.internalBattle
            @battle.pbDisplay(_INTL("But it failed!")) if show_message
            return true
        end
        return _cc_pbMoveFailed?(user, targets, show_message)
    end
end
