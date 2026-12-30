class PokeBattle_Battle
    def pbRandom(x); return rand(x); end # rubocop:disable Chasm/RawRandom -- the unsynced default, which synced battles override

    # Picks one element of array the same way pbRandom rolls dice - live/plain battles just
    # sample normally, but recorded/replayed battles route this through their random source
    # so the pick can be replayed exactly instead of drifting from Array#sample's own RNG.
    def pbRandomSample(array); return array.sample; end # rubocop:disable Chasm/RawRandom -- the unsynced default, which synced battles override

    # Runs the block with pbRandom and pbRandomSample off the battle's random source, for work
    # that runs only while recording, or on only one Cable Club client. An ordinary battle has
    # no source.
    def pbWithoutSyncedRandom
        return yield
    end

    # Has the battler's owner pick one of the options outside a move's use, as an ability may:
    # the player through a prompt, the AI by ai_default_index, or at random if that is nil.
    def pbChooseTriggeredOption(battler, options, optionNames, prompt, ai_default_index: nil)
        return options[0] if options.length <= 1
        return @decision_sync.choose_option(battler, options, optionNames, prompt, nil, ai_default_index) do
            next pbRandomSample(options) if @autoTesting
            unless battler.pbOwnedByPlayer? # Trainer AI
                next ai_default_index.nil? ? pbRandomSample(options) : options[ai_default_index]
            end
            chosenIndex = @decision_sync.option_choice(battler.index)
            if chosenIndex.nil?
                chosenIndex = @scene.pbChooseWithThinkingLoop(prompt, optionNames)
                @decision_sync.record_option_choice(battler.index, chosenIndex)
            end
            next options[chosenIndex]
        end
    end

    # Asks the player a yes/no question whose answer a replay needs, outside the command phase.
    # Answers share one queue, apart from the battlers' options: the question may be about an
    # NPC partner's battler, and a replay takes an option queued for one as a Cable Club peer's.
    def pbRecordedConfirm(msg)
        replayed = @decision_sync.option_choice(:confirm)
        return replayed unless replayed.nil?
        answer = pbDisplayConfirm(msg) ? true : false
        @decision_sync.record_option_choice(:confirm, answer)
        return answer
    end

    #=============================================================================
    # Information about the type and size of the battle
    #=============================================================================
    def wildBattle?; return @opponent.nil?; end
    def trainerBattle?; return !@opponent.nil?; end

    # Sets the number of battler slots on each side of the field independently.
    # For "1v2" names, the first number is for the player's side and the second
    # number is for the opposing side.
    def setBattleMode(mode)
        @sideSizes =
            case mode
            when "triple", "3v3" then [3, 3]
            when "3v2"           then [3, 2]
            when "3v1"           then [3, 1]
            when "2v3"           then [2, 3]
            when "double", "2v2" then [2, 2]
            when "2v1"           then [2, 1]
            when "1v3"           then [1, 3]
            when "1v2"           then [1, 2]
            else                      [1, 1] # Single, 1v1 (default)
            end
    end

    def singleBattle?
        return pbSideSize(0) == 1 && pbSideSize(1) == 1
    end

    def pbSideSize(index)
        return @sideSizes[index % 2]
    end

    def maxBattlerIndex
        player = 0
        opp = 1
        # cable club goes through the battlers in a synced order (pbSyncedBattlerIndices)
        # so we have to do the same here to get the sides right
        # doesn't matter in balanced matches but comes up with avatar summons
        if @client_id == 1
            player = 1
            opp = 0
        end
        return (pbSideSize(player) > pbSideSize(opp)) ? (pbSideSize(player) - 1) * 2 : (pbSideSize(opp) * 2) - 1
    end

    def bossBattle?
        return bossBattle
    end

    def roomActive?
        @field.eachEffect(true) do |_effect, _value, effectData|
            return true if effectData.is_room?
        end
        return false
    end

    def curseActive?(curseID)
        return @curses.include?(curseID)
    end

    def stolenItemTurnsToDust?(item = nil)
        return true if curseActive?(:CURSE_SUPER_ITEMS)
        return true if curseActive?(:CURSE_RECYCLING)
        return true if item && GameData::Item.get(item).super
        return false
    end

    def pbCheckNeutralizingGas(battler = nil)
        # Battler = the battler to switch out.
        # Should be specified when called from pbAttackPhaseSwitch
        # Should be nil when called from pbEndOfRoundPhase
        return unless @field.effectActive?(:NeutralizingGas)
        return if battler && !battler.hasActiveNeutralizingGas?
        gasActive = false
        eachBattler do |b|
            next if !b || b.fainted?
            next if battler && b.index == battler.index
            # if specified, the battler will switch out, so don't consider it.
            # neutralizing gas can be blocked with gastro acid, ending the effect.
            if b.hasActiveNeutralizingGas?
                gasActive = true
                break
            end
        end
        unless gasActive
            @field.disableEffect(:NeutralizingGas)
            pbPriority(true).each do |b|
                next if battler && b.index == battler.index
                b.pbEffectsOnSwitchIn
            end
        end
    end

    def abilitiesNeutralized?
        return @field.effectActive?(:NeutralizingGas)
    end

    def anyMonHasAbility?(ability)
        [@party1, @party2].each do |party|
            party.each do |pkmn|
                next if pkmn.nil?
                return true if pkmn.hasAbility?(ability)
            end
        end
        return false
    end

    def anyMonSlumberingShield?
        return anyMonHasAbility?(:SLUMBERINGSHIELD)
    end

    def anyMonSlumberingSword?
        return anyMonHasAbility?(:SLUMBERINGSWORD)
    end

    def pbCheckSlumbering
        if @turnCount == 10 && (
            (anyMonSlumberingShield? && !@field.effectActive?(:SlumberingShieldReady)) ||
            (anyMonSlumberingSword? && !@field.effectActive?(:SlumberingSwordReady)))
            pbDisplay(_INTL("The battle reaches an apex!"))
            @field.applyEffect(:SlumberingShieldReady) if anyMonSlumberingShield?
            @field.applyEffect(:SlumberingSwordReady) if anyMonSlumberingSword?
        end
    end

    def pbCheckAlliedAbility(abil, idxBattler = 0, nearOnly = false)
        eachSameSideBattler(idxBattler) do |b|
            next if nearOnly && !b.near?(idxBattler)
            return b if b.hasActiveAbility?(abil)
        end
        return nil
    end

    def useEmpoweredStatusMoves
        # Have bosses use empowered moves if appropriate
        eachBattler do |b|
            next unless b.boss?
            next unless b.hasEmpoweredStatusMove?
            avatarData = GameData::Avatar.get(b.species.to_sym)
            next if b.avatarPhase == avatarData.num_phases
            next if b.hp > b.avatarPhaseLowerHealthBound
            usedEmpoweredMove = false

            # Begin the phase change
            b.bossAI.startPhaseChange(b, self)
            showMessages = $Options.avatar_mechanics_messages == 0

            # Reset debuffs
            if PRIMEVAL_MOVES_RESET_DEBUFFS
                pbAnimation(:REFRESH, b, b)
                pbDisplaySlower(_INTL("{1} wiped the slate clean.", b.pbThis)) if showMessages
                b.pbCureStatus
                b.pbCureStatus # Duplicated intentionally
                b.pbResetLoweredStatSteps(true)
                b.disableLoweredBaseStatEffects
                b.resetAbilities
                b.eachEffect(true) do |effect, _value, data|
                    next unless data.avatars_purge || data.is_mental?
                    b.disableEffect(effect)
                end
            end

            b.lastRoundMoved = 0
            b.pbCancelMoves # Cancels multi-turn moves

            # Use each empowered status move
            b.phaseTransitioning = true
            b.eachEmpoweredStatusMove do |move, index|
                if showMessages
                    if usedEmpoweredMove
                        pbDisplaySlower(_INTL("What?! Even more energy rises up from inside {1}!!", b.pbThis(true)))
                    else
                        pbDisplaySlower(_INTL("A great energy rises up from inside {1}!", b.pbThis(true)))
                    end
                end

                b.pbUseMove([:UseMove, index, move, -1, 0])
                usedEmpoweredMove = true
            end
            b.phaseTransitioning = false

            next unless usedEmpoweredMove

            # Swap to post-empowerment moveset
            b.avatarPhase += 1
            movesetToAssign = avatarData.arrayOfMoveSets[b.avatarPhase - 1]
            echoln("ERROR: Unable to change moveset.") if movesetToAssign.nil?
            b.assignMoveset(movesetToAssign)
            b.empoweredTimer = 0
            @scene.pbRefresh

            # Reset fear
            pbParty(0).each_with_index do |pkmn, _i|
                next unless pkmn
                pkmn.removeFear(self) if pkmn.afraid?
            end

            # Allow the player to swap to any pokemon that are no longer afraid
            pbEORSwitch
        end
    end

    # moveIDOrIndex is either the index of the move on the user's move list (Integer)
    # or it's the ID of the move to be used (Symbol)
    def forceUseMove(forcedMoveUser, moveIDOrIndex, target = -1, specialUsage = true, usageMessage = nil, moveUsageEffect: nil, ability: nil, aiCheck: false)
        if moveIDOrIndex.is_a?(Symbol)
            fakeMove = PokeBattle_Move.from_pokemon_move(self, Pokemon::Move.new(moveIDOrIndex))
        else
            fakeMove = forcedMoveUser.moves[moveIDOrIndex]
        end

        if aiCheck
            if target >= 0
                @battleAI.pbGetMoveScore(fakeMove, forcedMoveUser, @battlers[target], forcedMoveUser.ownersPolicies)
            else
                newChoice, = @battleAI.pbEvaluateMoveTrainer(forcedMoveUser, fakeMove, random: true)
                if newChoice
                    return newChoice[0]
                else
                    return 0 # No valid targets
                end
            end
        end

        oldLastRoundMoved = forcedMoveUser.lastRoundMoved
        if specialUsage
            @specialUsage = true
            # NOTE: Petal Dance being used shouldn't lock the
            #       battler into using that move, and shouldn't contribute to its
            #       turn counter if it's already locked into Petal Dance.
            oldCurrentMove = forcedMoveUser.currentMove
            oldOutrageTurns = forcedMoveUser.effects[:Rampaging]
            forcedMoveUser.effects[:Rampaging] += 1 if forcedMoveUser.effectActive?(:Rampaging)
        end

        # Show explanatory information
        pbShowAbilitySplash(forcedMoveUser, ability, true) if ability
        pbDisplay(usageMessage) unless usageMessage.nil?
        pbHideAbilitySplash(forcedMoveUser) if ability

        moveID = moveIDOrIndex.is_a?(Symbol) ? moveIDOrIndex : nil
        moveIndex = moveIDOrIndex.is_a?(Integer) ? moveIDOrIndex : -1

        cantForceMove = false
        if forcedMoveUser.asleep?
            forcedMoveUser.pbContinueStatus(:SLEEP)
            unless fakeMove.usableWhenAsleep? # Snore/Sleep Talk
                forcedMoveUser.onMoveFailed(fakeMove, false)
                cantForceMove = true
            end
        end

        unless cantForceMove
            oldIgnoreChoiceLock = forcedMoveUser.ignoreChoiceLock
            forcedMoveUser.ignoreChoiceLock = true

            begin
                PBDebug.logonerr do
                    forcedMoveUser.effects[moveUsageEffect] = true unless moveUsageEffect.nil?
                    forcedMoveUser.pbUseMoveSimple(moveID, target, moveIndex, specialUsage)
                    forcedMoveUser.effects[moveUsageEffect] = false unless moveUsageEffect.nil?
                end
            ensure
                forcedMoveUser.ignoreChoiceLock = oldIgnoreChoiceLock
            end
        end

        forcedMoveUser.lastRoundMoved = oldLastRoundMoved
        if specialUsage
            forcedMoveUser.effects[:Rampaging] = oldOutrageTurns
            forcedMoveUser.currentMove = oldCurrentMove
        end
        @specialUsage = false
        pbJudge
        return if @decision > 0
    end

    def getBattleMoveInstanceFromID(move_id)
        return PokeBattle_Move.from_pokemon_move(self, Pokemon::Move.new(move_id))
    end

    def allEffectHolders(&)
        yield @field
        @sides.each(&)
        @positions.each_with_index do |position, _index|
            yield position unless position.nil?
        end
        eachBattler do |b|
            yield b unless b.nil?
        end
    end

    def pbSetSeen(battler)
        return unless battler
        pbMarkShown(battler)
        return unless @internalBattle
        pbPlayer.pokedex.register(battler.displaySpecies, battler.displayGender, battler.displayForm)
    end

    # Unlike usedInBattle, counts a Pokémon disguised by Illusion as the one it looks like.
    def pbMarkShown(battler)
        @shownPokemon[battler.displayPokemon] = true
    end

    def pokemonShown?(pokemon)
        return @shownPokemon.key?(pokemon)
    end

    def nextPickupUse
        @nextPickupUse += 1
        return @nextPickupUse
    end

    def firstTurnThisRound?
        return @commandPhasesThisRound.zero?
    end

    # Normally only the player's reveals matter, since the AI uses this to react fairly to the
    # human's hidden info and already has full knowledge of its own (NPC) side. Online,
    # both sides are real players, so the opponent's reveals matter too, for the Poké X-Ray's
    # note-taking display (PartyShowcaseRevealState.rb). Tracking them is safe, since no AI
    # chooses for the opponent's side online: BattleDecisionSync::NetworkPeerBackend receives
    # its choices. Reveals under an Illusion are left out online, as the notes would show them
    # on the disguised Pokémon's own row and give it away.
    def tracksRevealsOf?(battler)
        return !battler.hiddenByIllusion? if is_online?
        return battler.pbOwnedByPlayer?
    end

    def aiLearnsAbility(battler, ability)
        return unless tracksRevealsOf?(battler)
        return if @knownAbilities[battler.pokemon.personalID].include?(ability)
        @knownAbilities[battler.pokemon.personalID].push(ability)
        echoln("[AI LEARNING] The AI is now aware of #{battler.pbThis(true)}'s ability #{ability}")
    end

    def aiLearnsPokemonAbility(pkmn, ownerIndex, ability)
        return unless ownerIndex == 0 || is_online?
        return if @knownAbilities[pkmn.personalID].include?(ability)
        @knownAbilities[pkmn.personalID].push(ability)
        echoln("[AI LEARNING] The AI is now aware of #{pkmn.name}'s ability #{ability}")
    end

    # If given an array, returns true if the AI knows of ANY of the listed abilities
    def aiKnowsAbility?(pokemon, checkAbility)
        knownAbilitiesOfMon = @knownAbilities[pokemon.personalID]
        return false if knownAbilitiesOfMon.nil?
        if checkAbility.is_a?(Array)
            checkAbility.each do |specificAbility|
                return true if knownAbilitiesOfMon.include?(specificAbility)
            end
            return false
        else
            return knownAbilitiesOfMon.include?(checkAbility)
        end
    end

    def aiKnownAbilities(pokemon)
        initializeKnownAbilities(pokemon) unless @knownAbilities.include?(pokemon.personalID)
        return @knownAbilities[pokemon.personalID]
    end

    def aiLearnsItem(battler, item)
        return unless tracksRevealsOf?(battler)
        return if @knownItems[battler.pokemon.personalID].include?(item)
        @knownItems[battler.pokemon.personalID].push(item)
        echoln("[AI LEARNING] The AI is now aware of #{battler.pbThis(true)}'s item #{item}")
    end

    # If given an array, returns true if the AI knows of ANY of the listed abilities
    def aiKnowsItem?(pokemon, checkItem)
        knownItemsOfMon = @knownItems[pokemon.personalID]
        return false if knownItemsOfMon.nil?
        if checkItem.is_a?(Array)
            checkItem.each do |specificItem|
                return true if knownItemsOfMon.include?(specificItem)
            end
            return false
        else
            return knownItemsOfMon.include?(checkItem)
        end
    end

    def aiKnownItems(pokemon)
        initializeKnownItems(pokemon) unless @knownItems.include?(pokemon.personalID)
        return @knownItems[pokemon.personalID]
    end

    def aiSeesMove(battler, moveID)
        return unless tracksRevealsOf?(battler)
        return if battler.boss?
        moveID = moveID.id if moveID.is_a?(PokeBattle_Move)
        array = @knownMoves[battler.pokemon.personalID]
        array = [] if array.nil?
        array.push(moveID) unless array.include?(moveID)
    end

    def aiKnownMoves(pokemon)
        initializeKnownMoves(pokemon) unless @knownMoves.include?(pokemon.personalID)
        return @knownMoves[pokemon.personalID]
    end

    def actionTargets?(user, action, battler)
        return false if action[0] != :UseMove
        target_data = action[2].pbTarget(user)
        if target_data.num_targets > 1
            return pbMoveCanTarget?(user.index, battler.index, target_data)
        elsif target_data.num_targets == 0
            return false
        else
            return action[3] == battler.index
        end
    end

    def predictable?(predictor, idxBattler)
        return false unless predictor.ownersPolicies.include?(:PREDICTS_PLAYER)
        return false unless @battlers[idxBattler].pbOwnedByPlayer?
        return false unless @predictedActions[idxBattler]
        return true
    end

    # With onlyBeforePredictor, a predicted switch-out move counts only if it goes before the predictor
    def aiPredictsSwitch?(predictor, idxBattler, onlyBeforePredictor = false)
        return false unless predictable?(predictor, idxBattler)
        predictedAction = @predictedActions[idxBattler]
        return true if predictedAction[0] == :SwitchOut
        return false unless predictedAction[0] == :UseMove && predictedAction[2].switchOutMove?
        return true unless onlyBeforePredictor
        return @battleAI.userMovesFirst?(predictedAction[2], @battlers[idxBattler], predictor)
    end

    def aiPredictsAttack?(predictor, idxBattler, againstPredictor = false, categoryOnly = -1)
        return true unless predictable?(predictor, idxBattler)
        predictedAction = @predictedActions[idxBattler]
        return false unless predictedAction[0] == :UseMove
        return false unless predictedAction[2].damagingMove?(true)
        return false if againstPredictor && !actionTargets?(@battlers[idxBattler], predictedAction, predictor)
        return false if categoryOnly != -1 && predictedAction[2].category_override != categoryOnly
        return true
    end

    def aiPredictsStatus?(predictor, idxBattler, againstPredictor = false)
        return false unless predictable?(predictor, idxBattler)
        predictedAction = @predictedActions[idxBattler]
        return false unless predictedAction[0] == :UseMove
        return false if predictedAction[2].damagingMove?(true)
        return false if againstPredictor && !actionTargets?(@battlers[idxBattler], predictedAction, predictor)
        return true
    end

    def typeEffectivenessMult(mult)
        if @field.effectActive?(:PolarizedRoom)
            if Effectiveness.super_effective?(mult)
                mult *= 1.25
            elsif Effectiveness.not_very_effective?(mult)
                mult *= 0.75
            end
        end
        return mult
    end

    def gravityIntensified?
        return true if @field.effectActive?(:Gravity)
        return true if @field.effectActive?(:WarpingCore)
        return false
    end
end

def getAbilityName(ability)
    abilityData = GameData::Ability.try_get(ability)
    return "ERROR" if abilityData.nil?
    return abilityData.name
end

def getItemName(item)
    itemData = GameData::Item.try_get(item)
    return "ERROR" if itemData.nil?
    return itemData.name
end

def getMoveName(move)
    moveData = GameData::Move.try_get(move)
    return "ERROR" if moveData.nil?
    return moveData.name
end

def getBattleMoveInstanceFromID(move_id)
    return PokeBattle_Move.from_pokemon_move(nil, Pokemon::Move.new(move_id))
end

# Is it allowed to be called from other moves
def canInvokeMove?(move)
    if move.is_a?(PokeBattle_Move)
        battleMoveInstance = move
    elsif move.is_a?(Pokemon::Move)
        battleMoveInstance = getBattleMoveInstanceFromID(move.id)
    else
        battleMoveInstance = getBattleMoveInstanceFromID(move)
    end
    return false if battleMoveInstance.function == "Invalid"
    return false if battleMoveInstance.callsAnotherMove?
    return false if battleMoveInstance.forceSwitchMove?
    return false if battleMoveInstance.switchOutMove?
    return false if battleMoveInstance.is_a?(PokeBattle_TwoTurnMove)
    return false if battleMoveInstance.is_a?(PokeBattle_HelpingMove)
    return false if battleMoveInstance.is_a?(PokeBattle_ProtectMove)
    return false if GameData::Move.get(battleMoveInstance.id).uninvocable?
    return true
end
