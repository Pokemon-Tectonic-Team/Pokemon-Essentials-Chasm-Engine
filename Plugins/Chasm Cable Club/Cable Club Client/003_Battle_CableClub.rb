class PokeBattle_Battle
    attr_reader :client_id

    def is_online?
        return !@client_id.nil?
    end
end

class PokeBattle_CableClub < PokeBattle_Battle
    include PokeBattle_BattleRandomSync

    # How many random values to ask the server for at the start of the battle, and
    # at least how many whenever a roll finds none buffered.
    RANDOM_BATCH_SIZE = 64

    attr_reader :connection
    attr_reader :rngCalls

    def initialize(connection, client_id, scene, player_party, opponent_party, opponent)
        @connection = connection
        @client_id = client_id
        # Disable custom backsprite feature because overriding the player Trainer messes with Tribes
        # online_back_check = GameData::TrainerType.player_back_sprite_filename($Trainer.online_trainer_type)
        # if online_back_check
        #   player = NPCTrainer.new($Trainer.name, $Trainer.online_trainer_type)
        # else
        #   player = NPCTrainer.new($Trainer.name, $Trainer.trainertype)
        # end
        # attach parties to trainers for tribe calculations
        # player.party = player_party
        player = $Trainer
        opponent.party = opponent_party
        super(scene, player_party, opponent_party, [player], [opponent])
        @battleAI = PokeBattle_CableClub_AI.new(self)
        # The relay server generates the random values and sends both peers the same
        # ones, so neither client can dictate rolls to the other.
        @random_source = BattleRandomSource.new(mode: :network_replay, log: [])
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

    # Override command phase to swap AI and player order
    def pbCommandPhase
        @scene.pbBeginCommandPhase

        # Reset choices if commands can be shown
        @battlers.each_with_index do |b, i|
            next unless b
            pbClearChoice(i) if pbCanShowCommands?(i)
        end

        # Reset choices to perform Mega Evolution if it wasn't done somehow
        (0...2).each do |side|
            @megaEvolution[side].each_with_index do |megaEvo, i|
                @megaEvolution[side][i] = -1 if megaEvo >= 0
            end
        end

        preSelectionAlerts

        investigatorAlerts

        # Choose actions for the round (Player first, then "AI" online oponent)

        # Turn skipped due to ambush
        if @turnCount == 0 && @foeAmbushing
            # The player is ambushed by the foe!
            pbDisplayBossNarration(_INTL("You were <imp>ambushed</imp>! The foe gets a free turn!"))
            eachSameSideBattler do |b|
                b.extraMovesPerTurn = 0
            end
        else
            pbCommandPhaseLoop(true) # Player chooses their actions
        end

        # Turn skipped due to ambush
        if @turnCount == 0 && @playerAmbushing
            # Player ambushes successfully!
            pbDisplayBossNarration(_INTL("Your foe was <imp>ambushed</imp>! You get a free turn!"))
            eachOtherSideBattler do |b|
                b.extraMovesPerTurn = 0
            end
        else
            # AI chooses their actions
            pbCommandPhaseLoop(false)
        end

        return if @decision != 0 # Battle ended, stop choosing actions

        triggerAllChoicesDialogue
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

    # PokeBattle_BattleRandomSync hook: counts the roll and records diagnostics
    # about it for the desync log.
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

    # Added optional args to not make v18 break.
    def pbSwitchInBetween(index, lax = false, cancancel = false, safeSwitch = nil)
        if pbOwnedByPlayer?(index)
            choice = super(index, checkLaxOnly: lax, canCancel: cancancel, safeSwitch: safeSwitch)
            # bug fix for the unknown type :switch. cause: going into the pokemon menu then backing out and attacking, which sends the switch symbol regardless.
            if !cancancel # forced switches do not allow canceling, and both sides would expect a response.
                @connection.send do |writer|
                    writer.sym(:switch)
                    writer.int(choice)
                end
            end
            return choice
        else
            result = nil
            pbWaitForMessage(status_text: "Waiting") do |type, record|
                raise CableClub::DesyncError, "Unknown message: #{type}" unless type == :switch
                result = record.int
                true
            end
            return result
        end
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

    # Rearrange the battlers into a consistent order, do the function, then restore the order.
    def pbCalculatePriority(*args)
        battlers = @battlers.dup
        begin
            order = CableClub.pokemon_order(@client_id)
            order.each_with_index do |o, i|
                @battlers[i] = battlers[o]
            end
            return super
        ensure
            @battlers = battlers
        end
    end

    def pbCanShowCommands?(idxBattler)
        last_index = pbGetOpposingIndicesInOrder(0).reverse.last
        return true if last_index == idxBattler
        return super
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
            battlers = []
            order = CableClub.pokemon_order(@client_id)
            order.each_with_index do |o, i|
                battlers[i] = @battlers[o]
            end
            battlers.each do |b|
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
end

class PokeBattle_CableClub_AI < PokeBattle_AI
    def pbDefaultChooseEnemyCommand(index)
        echoln("Cable Club: Start AI check")
        # Sort ascending so both clients assign choices to matching battlers.
        # In 2v1 (after avatar summoning), pbGetOpposingIndicesInOrder returns [0,2]
        # and reversing it gives [2,0], but the receiver expects ascending order [0,2].
        # Sorting is equivalent to .reverse for 2v2 ([2,0]→[0,2]) while also being
        # correct for 2v1 ([0,2]→[0,2]).
        our_indices = @battle.pbGetOpposingIndicesInOrder(1).sort
        their_indices = @battle.pbGetOpposingIndicesInOrder(0).reverse
        # Sends our choices after they have all been locked in.
        if index == their_indices.last
            echoln("Cable Club: Sending choices")
            # TODO: patch this up to be index agnostic.
            # Would work fine if restricted to single/double battles
            target_order = CableClub.pokemon_target_order(@battle.client_id)
            @battle.connection.send do |writer|
                writer.sym(:battle_data)
                # Send Extra Battle Mechanics
                writer.sym(:mechanic)
                # Mega Evolution
                mega = @battle.megaEvolution[0][0]
                mega ^= 1 if mega >= 0
                writer.int(mega)
                # Send Choices for Player's Mons
                our_indices.each do |our_index|
                    writer.sym(:choice)
                    # choice picked was changed to be a symbol now.
                    writer.sym(@battle.choices[our_index][0])
                    writer.int(@battle.choices[our_index][1])
                    move = !!@battle.choices[our_index][2]
                    writer.nil_or(:bool, move)
                    # -1 invokes the RNG, out of order (somehow?!) which causes desync.
                    # But this is a single battle, so the only possible choice is the foe.
                    if @battle.singleBattle? && @battle.choices[our_index][3] == -1
                        @battle.choices[our_index][3] = their_indices[0]
                    end
                    # Target from their POV.
                    our_target = @battle.choices[our_index][3]
                    their_target = begin
                        target_order[our_target]
                    rescue StandardError
                        our_target
                    end
                    writer.int(their_target)
                end
                echoln("Cable Club: Sent choices")
            end
            echoln("Cable Club: Waiting for opponent's choices")
            @battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
                raise CableClub::DesyncError, "Unknown message: #{type}" unless type == :battle_data
                loop do
                    case (t = record.sym)
                    when :mechanic
                        @battle.megaEvolution[1][0] = record.int
                    when :choice
                        echoln("Cable Club: Receiving opponent's choice")
                        their_index = their_indices.shift
                        partner_pkmn = @battle.battlers[their_index]
                        @battle.choices[their_index][0] = record.sym
                        @battle.choices[their_index][1] = record.int
                        move = record.nil_or(:bool)
                        if move
                            move = (@battle.choices[their_index][1] < 0) ? @battle.struggle : partner_pkmn.getMoves[@battle.choices[their_index][1]]
                        end
                        @battle.choices[their_index][2] = move
                        @battle.choices[their_index][3] = record.int
                        if their_indices.empty?
                            echoln("Cable Club: Received all opponent's choices")
                            break
                        end
                    else
                        raise CableClub::DesyncError, "Unknown message: #{t}"
                    end
                end
                true
            end
        end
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
