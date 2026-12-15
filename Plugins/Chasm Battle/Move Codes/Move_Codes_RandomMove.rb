#===============================================================================
# Uses a random move the user knows. Fails if user is not asleep.
#===============================================================================
class PokeBattle_Move_UseRandomUserMoveIfAsleep < PokeBattle_Move
    def usableWhenAsleep?; return true; end
    def callsAnotherMove?; return true; end

    def getSleepTalkMoves(user)
        sleepTalkMoves = []
        user.eachMoveWithIndex do |m, i|
            next unless @battle.canInvokeMove?(m)
            next unless @battle.pbCanChooseMove?(user.index, i, false, true)
            sleepTalkMoves.push(i)
        end
        return sleepTalkMoves
    end

    def pbMoveFailed?(user, _targets, show_message)
        unless user.asleep?
            @battle.pbDisplay(_INTL("But it failed, since {1} isn't asleep!", user.pbThis(true))) if show_message
            return true
        end
        if getSleepTalkMoves(user).empty?
            if show_message
                @battle.pbDisplay(_INTL("But it failed, since none of {1}'s moves can be used from Sleep Talk!", user.pbThis(true)))
            end
            return true
        end
        return false
    end

    def pbEffectGeneral(user)
        choice = @battle.pbRandomSample(getSleepTalkMoves(user))
        user.pbUseMoveSimple(user.getMoves[choice].id, user.pbDirectOpposing.index)
    end

    def getEffectScore(user, _target)
        return randomMovesEffectScore(user, self)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL("Can't call focusing moves, moves that call other moves, " \
                             "Two Turn moves, Mimic, or Sketch.")
    end
end

#===============================================================================
# Uses a random move known by any non-user Pokémon in the user's party. (Assist)
#===============================================================================
class PokeBattle_Move_UseRandomMoveFromUserParty < PokeBattle_Move
    def callsAnotherMove?; return true; end

    def getAssistMoves(user)
        assistMoves = []
        @battle.pbParty(user.index).each_with_index do |pkmn, i|
            next if !pkmn || i == user.pokemonIndex
            next if pkmn.egg?
            pkmn.moves.each do |move|
                next unless @battle.canInvokeMove?(move)
                assistMoves.push(move.id)
            end
        end
        return assistMoves
    end

    def pbMoveFailed?(user, _targets, show_message)
        if getAssistMoves(user).empty?
            if show_message
                @battle.pbDisplay(_INTL("But it failed, since there are no moves {1} can use!", user.pbThis(true)))
            end
            return true
        end

        return false
    end

    def pbEffectGeneral(user)
        move = @battle.pbRandomSample(getAssistMoves(user))
        user.pbUseMoveSimple(move)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL(
            "Can't call moves that alter the moveset, moves that counter, moves that redirect or steal moves, moves that steal items, Focusing moves, moves that force switches, two turn moves, Protect moves, Helping Hand moves, moves that call other moves, or Destiny Bond." # rubocop:disable Layout/LineLength
        )
    end
end

#===============================================================================
# Uses a random move that exists. (Metronome)
#===============================================================================
class PokeBattle_Move_UseRandomNonSignatureMove < PokeBattle_Move
    def callsAnotherMove?; return true; end

    def initialize(battle, move)
        super
        @metronomeMoves = []
        GameData::Move::DATA.each_key do |move_id|
            move_data = GameData::Move.get(move_id)
            next unless move_data.learnable?
            next if move_data.uninvocable?
            next if move_data.is_signature?
            next if move_data.empoweredMove?
            if battle
                next unless battle.canInvokeMove?(move_id)
            elsif move_data.uninvocable?
                next
            end
            @metronomeMoves.push(move_data.id)
        end
    end

    def pbMoveFailed?(_user, _targets, show_message)
        if @metronomeMoves.empty?
            @battle.pbDisplay(_INTL("But it failed, since there are no moves to use!")) if show_message
            return true
        end
        return false
    end

    def pbEffectGeneral(user)
        choice = @battle.pbRandomSample(@metronomeMoves)
        user.pbUseMoveSimple(choice)
    end

    def getEffectScore(user, _target)
        return randomMovesEffectScore(user, self)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL(
            "Can't call moves that affect the moveset, moves that redirect or steal moves, moves that steal items, Recharge moves, moves that counter, Focus moves, Protect moves, Helping Hand moves, Snore, After You, or Quash." # rubocop:disable Layout/LineLength
        )
    end
end

#===============================================================================
# The user is given the choice of using one of 3 randomly chosen status moves. (Discovered Power)
#===============================================================================
class PokeBattle_Move_UseChoiceOf3RandomNonSignatureStatusMoves < PokeBattle_Move
    def callsAnotherMove?; return true; end

    def initialize(battle, move)
        super
        @discoverableMoves = []
        GameData::Move::DATA.each_key do |move_id|
            move_data = GameData::Move.get(move_id)
            next unless move_data.category == 2 # Status moves only
            next if move_data.function_code == "Invalid"
            next if move_data.is_signature?
            next unless move_data.learnable?
            if battle
                next unless battle.canInvokeMove?(move_id)
            elsif move_data.uninvocable?
                next
            end
            @discoverableMoves.push(move_data.id)
        end
    end

    def resolutionChoice(user, replayed_choice)
        validMoves = []
        validMoveNames = []
        until validMoves.length == 3
            movePossibility = @battle.pbRandomSample(@discoverableMoves)
            unless validMoves.include?(movePossibility)
                validMoves.push(movePossibility)
                validMoveNames.push(getMoveName(movePossibility))
            end
        end

        if @battle.autoTesting
            @chosenMove = validMoves.sample
        elsif !user.pbOwnedByPlayer? # Trainer AI
            @chosenMove = validMoves[0]
        elsif !replayed_choice.nil?
            @chosenMove = replayed_choice
        else
            chosenIndex = @battle.scene.pbChooseWithThinkingLoop(_INTL("Which move should {1} use?", user.pbThis(true)), validMoveNames)
            @chosenMove = validMoves[chosenIndex]
            return @chosenMove
        end
    end

    def pbEffectGeneral(user)
        user.pbUseMoveSimple(@chosenMove) if @chosenMove
    end

    def resetMoveUsageState
        @chosenMove = nil
    end

    def getEffectScore(user, _target)
        return randomMovesEffectScore(user, self)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL(
            "Can't call Signature moves, moves that affect the moveset, Recharge moves, moves that counter, Focus moves, Protect moves, Helping Hand moves, or moves that call another move."
        )
    end
end

#===============================================================================
# Uses a random special Dragon-themed move, then a random physical Dragon-themed move. (Archmyth)
#===============================================================================
class PokeBattle_Move_UseTwoRandomDragonThemedMoves < PokeBattle_Move
    def callsAnotherMove?; return true; end

    def initialize(battle, move)
        super
        @invocationMovesPhysical = [
            :DRAGONCLAW,
            :DRAGONCLAW,
            :CRUNCH,
            :EARTHQUAKE,
            :DUALWINGBEAT,
        ]

        @invocationMovesSpecial = [
            :DRAGONBREATH,
            :DRAGONBREATH,
            :FLAMETHROWER,
            :MIASMA,
            :FROSTBREATH,
        ]
    end

    def pbEffectGeneral(user)
        user.pbUseMoveSimple(@battle.pbRandomSample(@invocationMovesSpecial))
        user.pbUseMoveSimple(@battle.pbRandomSample(@invocationMovesPhysical))
    end

    def getEffectScore(user, _target)
        return randomMovesEffectScore(user, self)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL("Physical moves that can be called:")
        @invocationMovesPhysical.uniq.each do |moveID|
            detailsList << GameData::Move.get(moveID).name
        end

        detailsList << _INTL("Special moves that can be called:")
        @invocationMovesSpecial.uniq.each do |moveID|
            detailsList << GameData::Move.get(moveID).name
        end
    end
end

#===============================================================================
# The user is given the choice of using one of 3 randomly chosen moves (Selective Memory)
# in a predetermined list of non-Psychic attacks.
#===============================================================================
class PokeBattle_Move_UseChoiceOf3RandomNonSignatureNonPsychicDamagingMoves < PokeBattle_Move
    def callsAnotherMove?; return true; end

    def initialize(battle, move)
        super
        @selectableMoves = %i[
            HYPERVOICE
            FLAMETHROWER
            BUBBLEBLASTER
            ENERGYBALL
            THUNDERBOLT
            ICEBEAM
            AURASPHERE
            MIASMA
            EARTHPOWER
            COLDFRONT
            BUGBUZZ
            POWERGEM
            SHADOWBALL
            DRAGONPULSE
            DARKALLURE
            FLASHCANNON
            MOONBLAST
            CLEARSMOG
            HEX
            SHORTCIRCUIT
            CHARGEBEAM
            BLUSTER
            BLOSSOM
            HYPERBEAM
        ]
    end

    def resolutionChoice(user, replayed_choice)
        validMoves = []
        validMoveNames = []
        until validMoves.length == 3
            movePossibility = @battle.pbRandomSample(@selectableMoves)
            unless validMoves.include?(movePossibility)
                validMoves.push(movePossibility)
                validMoveNames.push(getMoveName(movePossibility))
            end
        end

        if @battle.autoTesting
            @chosenMove = validMoves.sample
        elsif !user.pbOwnedByPlayer? # Trainer AI
            @chosenMove = validMoves[0]
        elsif !replayed_choice.nil?
            @chosenMove = replayed_choice
        else
            chosenIndex = @battle.scene.pbChooseWithThinkingLoop(_INTL("Which move should {1} use?", user.pbThis(true)), validMoveNames)
            @chosenMove = validMoves[chosenIndex]
            return @chosenMove
        end
    end

    def pbEffectGeneral(user)
        user.pbUseMoveSimple(@chosenMove) if @chosenMove
    end

    def resetMoveUsageState
        @chosenMove = nil
    end

    def getEffectScore(user, _target)
        return randomMovesEffectScore(user, self)
    end

    def getDetailsForMoveDex(detailsList = [])
        detailsList << _INTL("Moves that can be rolled:")
        @selectableMoves.each do |moveID|
            detailsList << GameData::Move.get(moveID).name
        end
    end
end
