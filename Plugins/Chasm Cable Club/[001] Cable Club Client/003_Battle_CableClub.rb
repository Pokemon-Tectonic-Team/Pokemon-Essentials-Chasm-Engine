class PokeBattle_Battle
  attr_reader :client_id
  def is_online?
    return @client_id != nil
  end
end

class PokeBattle_CableClub < PokeBattle_Battle
  include PokeBattle_BattleRandomSync
  # Sizing for the server-fed random buffer: fire off a refill once headroom drops
  # to RANDOM_PREFETCH_THRESHOLD, requesting RANDOM_BATCH_SIZE more - generous
  # enough that pbEnsureRandomAvailable's blocking fallback should essentially
  # never trigger mid-computation.
  RANDOM_BATCH_SIZE = 64
  RANDOM_PREFETCH_THRESHOLD = 16

  attr_reader :connection
  attr_reader :rngCalls
  # The opponent's full team-preview roster (nil if team preview was off this match), kept
  # around purely so the Poké X-Ray's note-taking display can still list previewed Pokémon
  # the opponent never sent out, marking them "Not Brought" once the pick cap is reached.
  attr_reader :previewed_opponent_party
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
    # Tribes (TribalBonus.rb) should count against everyone a trainer brought to Cable Club, not
    # just whoever they picked to fight this particular battle (e.g. Pick 4 formats) - so give both
    # sides an explicit standby_party (Trainer#standby_party) covering their whole brought roster.
    # player.party (== $Trainer.party) already is that whole roster, since unlike opponent.party
    # above it's never reassigned to the battle subset - kept explicit here anyway so both sides
    # are set up the same way and neither relies on that as an unstated assumption.
    player.standby_party = player.party
    opponent.standby_party = opponent_standby_party || opponent_party
    super(scene, player_party, opponent_party, [player], [opponent])
    @battleAI  = PokeBattle_CableClub_AI.new(self)
    # Server-authoritative RNG: the relay server generates the shared value stream and
    # broadcasts identical batches to both peers, so neither client can dictate rolls to
    # the other. See BattleRandomSource's :network_replay mode and pbEnsureRandomAvailable below.
    @random_source = BattleRandomSource.new(mode: :network_replay, log: [])
    @random_batch_pending = false
    @rngCalls = 0
    request_random_batch(RANDOM_BATCH_SIZE)
    # Diagnostic RNG logging for desync debugging. Always buffered in memory, and only
    # written to disk if a desync is detected, or on battle end in Debug mode - so
    # battles that complete normally outside Debug mode don't clutter the Analysis folder.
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
      for side in 0...2
          @megaEvolution[side].each_with_index do |megaEvo, i|
              @megaEvolution[side][i] = -1 if megaEvo >= 0
          end
      end

      preSelectionAlerts

      if pbCheckGlobalAbility(:INVESTIGATOR)
          # Each of the player's pokemon (or NPC allies)
          eachSameSideBattler do |b|
              next unless b.hasActiveAbility?(:INVESTIGATOR)
              hasTarget = false
              b.eachOpposing { |bOpp| hasTarget = true }
              next unless hasTarget
              pbShowAbilitySplash(b, :INVESTIGATOR)
              # Cannot predict opponent online - no specific target named (and no RNG spent
              # picking one), unlike the offline version which samples a target to name.
              pbDisplay(_INTL("{1} cannot get a read on the opposing team!", b.pbThis))
              pbHideAbilitySplash(b)
          end
      end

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
  
  # PokeBattle_BattleRandomSync hook: record RNG diagnostics for desync debugging,
  # same content pbRandom used to build inline before @battleRNG was replaced by
  # the server-fed @random_source.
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

  # PokeBattle_BattleRandomSync hook: block until at least `count` more values are
  # buffered ahead of the cursor, requesting/receiving more from the server as needed.
  #
  # A single `count` can exceed RANDOM_BATCH_SIZE (e.g. Metronome's pbRandomSample
  # needs buffered_ahead >= @metronomeMoves.length - 1, which is most of the move
  # dex - hundreds of values, not 64) - so this must keep re-requesting bigger
  # batches for as long as it's still short, not fire a single fixed-size request
  # and then just wait for a reply that can never satisfy `count` on its own.
  def pbEnsureRandomAvailable(count)
    return if @random_source.buffered_ahead >= count
    pbWaitForMessage(until_condition: lambda {
      if !@random_batch_pending && @random_source.buffered_ahead < count
        request_random_batch([count - @random_source.buffered_ahead, RANDOM_BATCH_SIZE].max)
      end
      @random_source.buffered_ahead >= count
    })
  end

  # Sends a request for `count` more raw random values, no-op if one is already
  # outstanding (a reply refills the buffer for whatever the actual need turns
  # out to be, so there's no reason to have more than one request in flight).
  def request_random_batch(count)
    return if @random_batch_pending
    @random_batch_pending = true
    @connection.send do |writer|
      writer.sym(:request_random)
      writer.int(count)
    end
  end

  # Reads a :random_batch message's payload (a count followed by that many raw
  # integers) and appends the values to the random source's log.
  def receive_random_batch(record)
    count = record.int
    count.times { @random_source.log.push(record.int) }
    @random_batch_pending = false
  end

  # Every in-battle message that reflects a game decision piggybacks the sender's
  # current RNG call count right after the message symbol, so the receiver can
  # detect a silent RNG desync (a missed/extra roll somewhere) the moment the next
  # message arrives instead of it silently corrupting the rest of the battle -
  # unlike VS Recorder's per-turn full reseed, the server-fed random stream has no
  # resync checkpoint (see Phase 3.5 in the plan doc). Not used for :request_random/
  # :random_batch themselves - those are the RNG stream's own plumbing, not a
  # peer-to-peer game decision, so there's nothing meaningful to compare there.
  def pbSendBattleMessage(sym)
    @connection.send do |writer|
      writer.sym(sym)
      writer.int(@rngCalls)
      yield writer if block_given?
    end
  end

  # Reads the piggybacked RNG call count off an incoming message (call right after
  # matching on its sym, before consuming the rest of the payload) and raises
  # CableClub::DesyncError immediately on mismatch - already has full graceful-abort
  # handling via CableClub.do_battle's rescue clause.
  def pbCheckRngCalls(record)
    their_calls = record.int
    return if their_calls == @rngCalls
    raise CableClub::DesyncError, "RNG call count mismatch: local=#{@rngCalls}, remote=#{their_calls}"
  end

  # Spins Graphics/Input/the connection until either `until_condition` (a proc,
  # checked once per pump iteration) returns true, or - when a block is given -
  # the block returns truthy for some received message. Handles the two message
  # types every Cable Club wait point needs to react to regardless of what it's
  # actually waiting for: :forfeit, and an incoming :random_batch (which may
  # arrive at any wait point, since random-buffer prefetch requests are fired
  # independently of whatever else is happening). Anything else not recognized
  # by the block (or when no block is given at all) raises CableClub::DesyncError,
  # matching every wait loop's existing behavior.
  #
  # status_text, when given, shows the animated "status_text..." message window
  # other wait points already use. Left nil for waits that can be triggered from
  # arbitrary mid-computation points (the random-buffer wait) - forcing a message
  # window open there risks stomping on whatever the current animation already
  # has on screen.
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
          cw.text = _INTL(status_text + "." * (1 + ((frame / 8) % 3)))
          @scene.pbFrameUpdate(cw)
        end
        Graphics.update
        Input.update
        raise Connection::Disconnected.new("disconnected") if Input.trigger?(Input::BACK) && pbConfirmMessageSerious("Would you like to disconnect?")
        done = false
        @connection.update do |record|
          case (type = record.sym)
          when :forfeit
            pbSEPlay("Battle flee")
            pbDisplay(_INTL("{1} forfeited the match!", @opponent[0].full_name))
            @decision = 1
            pbAbort
          when :random_batch
            receive_random_batch(record)
          else
            raise CableClub::DesyncError, "Unknown message: #{type}" unless block_given?
            done = yield(type, record)
          end
        end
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
    Dir.mkdir("Analysis") unless Dir.exist?("Analysis")
    timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
    @desyncLogFilename = "Analysis/desync_log_client#{@client_id}_#{timestamp}.txt"
    File.open(@desyncLogFilename, "w:UTF-8") do |f|
      @desyncLogLines.each { |line| f.puts(line) }
      footer.each { |line| f.puts(line) }
    end
    return @desyncLogFilename
  end

  # Persists the desync log to disk after a desync is detected, so it can be
  # attached to a bug report. The backtrace is appended here rather than shown to the
  # player via pbPrintException, since that pops up a blocking dialog.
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
  def pbSwitchInBetween(index, lax=false, cancancel=false, safeSwitch=nil)
    if pbOwnedByPlayer?(index)
      choice = super(index, checkLaxOnly: lax, canCancel: cancancel, safeSwitch: safeSwitch)
      # bug fix for the unknown type :switch. cause: going into the pokemon menu then backing out and attacking, which sends the switch symbol regardless.
      if !cancancel # forced switches do not allow canceling, and both sides would expect a response.
        pbSendBattleMessage(:switch) { |writer| writer.int(choice) }
      end
      return choice
    else
      result = nil
      pbWaitForMessage(status_text: "Waiting") do |type, record|
        case type
        when :switch
          pbCheckRngCalls(record)
          result = record.int
          true
        else
          raise CableClub::DesyncError, "Unknown message: #{type}"
        end
      end
      return result
    end
  end

  def pbRun(idxPokemon, duringBattle=false)
    ret = super(idxPokemon, duringBattle)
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
      order = CableClub::pokemon_order(@client_id)
      order.each_with_index do |o,i|
        @battlers[i] = battlers[o]
      end
      return super(*args)
    ensure
      @battlers = battlers
    end
  end
  
  def pbCanShowCommands?(idxBattler)
    last_index = pbGetOpposingIndicesInOrder(0).reverse.last
    return true if last_index==idxBattler
    return super(idxBattler)
  end
  
  # avoid unnecessary checks and check in same order
  def pbEORSwitch(favorDraws=false)
    return if @decision>0 && !favorDraws
    return if @decision==5 && favorDraws
    pbJudge
    return if @decision>0
    # Check through each fainted battler to see if that spot can be filled.
    switched = []
    loop do
      switched.clear
      # check in same order
      battlers = []
      order = CableClub::pokemon_order(@client_id)
      order.each_with_index do |o,i|
        battlers[i] = @battlers[o]
      end
      battlers.each do |b|
        next if !b || !b.fainted?
        idxBattler = b.index
        next if !pbCanChooseNonActive?(idxBattler)
        if !pbOwnedByPlayer?(idxBattler)   # Opponent/ally is switching in
          idxPartyNew = pbSwitchInBetween(idxBattler)
          opponent = pbGetOwnerFromBattlerIndex(idxBattler)
          pbRecallAndReplace(idxBattler,idxPartyNew)
          switched.push(idxBattler)
        else
          idxPlayerPartyNew = pbGetReplacementPokemonIndex(idxBattler)   # Owner chooses
          pbRecallAndReplace(idxBattler,idxPlayerPartyNew)
          switched.push(idxBattler)
        end
      end
      break if switched.length==0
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
      target_order = CableClub::pokemon_target_order(@battle.client_id)
      @battle.pbSendBattleMessage(:battle_data) do |writer|
        # Send Extra Battle Mechanics
        writer.sym(:mechanic)
        # Mega Evolution
        mega=@battle.megaEvolution[0][0]
        mega^=1 if mega>=0
        writer.int(mega)
        # Send Choices for Player's Mons
        for our_index in our_indices
          pkmn = @battle.battlers[our_index]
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
          their_target = target_order[our_target] rescue our_target
          writer.int(their_target)
        end
        echoln("Cable Club: Sent choices")
      end
      echoln("Cable Club: Waiting for opponent's choices")
      @battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
        case type
        when :battle_data
          @battle.pbCheckRngCalls(record)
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
                move = (@battle.choices[their_index][1]<0) ? @battle.struggle : partner_pkmn.getMoves[@battle.choices[their_index][1]]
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
        else
          raise CableClub::DesyncError, "Unknown message: #{type}"
        end
      end
    end
  end

  def pbDefaultChooseNewEnemy(index, party)
    raise "Expected this to be unused."
  end
end

#===============================================================================
# Moves like Fire For Effect and Elemental Crunch ask the user to pick between
# several options mid-turn (outside the synced command phase). pbChooseOption's
# default treats any battler not owned by the local player as Trainer AI and
# just picks ai_default_index - which is wrong online, since that "AI" battler
# is actually the opponent's own Pokemon, being chosen for by a real person on
# their client. So if it's ours, send the chosen index once we know it; if it's
# theirs, wait for them to send theirs instead of guessing.
#===============================================================================
class PokeBattle_Move
  alias _cc_pbChooseOption pbChooseOption
  def pbChooseOption(user, options, optionNames, prompt, replayed_choice = nil, ai_default_index: 0)
    unless @battle.is_online? && options.length > 1
      return _cc_pbChooseOption(user, options, optionNames, prompt, replayed_choice, ai_default_index: ai_default_index)
    end
    if user.pbOwnedByPlayer?
      chosen = _cc_pbChooseOption(user, options, optionNames, prompt, replayed_choice, ai_default_index: ai_default_index)
      @battle.pbSendBattleMessage(:resolution_choice) { |writer| writer.int(options.index(chosen)) }
      return chosen
    else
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