KillInfo = Struct.new(:user, :move, :speed, :priority, :score, :consumesItem)

class PokeBattle_AI
    attr_reader :precalculatedChoices
    attr_reader :precalculatedDefensiveMatchup
    attr_accessor :battlePalace
    attr_accessor :battleArena

    def initialize(battle)
        @battle = battle
        @precalculatedChoices = {}
        @precalculatedDefensiveMatchup = {}
        @typeModCache = {}
    end

    def pbAIRandom(x); return rand(x); end

    def pbStdDev(choices)
        sum = 0
        n = 0
        choices.each do |c|
            sum += c[1]
            n += 1
        end
        return 0 if n < 2
        mean = sum.to_f / n
        varianceTimesN = 0
        choices.each do |c|
            next if c[1] <= 0
            deviation = c[1].to_f - mean
            varianceTimesN += deviation * deviation
        end
        # Using population standard deviation
        # [(n-1) makes it a sample std dev, would be 0 with only 1 sample]
        return Math.sqrt(varianceTimesN / n)
    end

    #=============================================================================
    # Choose an action
    #=============================================================================
    # The choice is recorded and replay skips making it, so it must not use up the battle's rolls.
    # What follows from the choice runs on replay too, so its rolls must come from them.
    def pbDefaultChooseEnemyCommand(idxBattler)
        @battle.pbWithoutSyncedRandom { chooseEnemyCommand(idxBattler) }
        pbEnemyCommandChosen(idxBattler)
    end

    def chooseEnemyCommand(idxBattler)
        return if @battle.pbAutoFightMenu(idxBattler) # Battle palace shenanigans
        battler = @battle.battlers[idxBattler]

        if battler.boss?
            pbChooseMovesBoss(idxBattler)
        elsif @battle.wildBattle? && @battle.opposes?(idxBattler) # Checks for opposing because it could be an partner trainer's pokemon
            pbChooseMovesWild(idxBattler)
        else
            return if !battler.effectActive?(:AutoPilot) && pbEnemyShouldWithdraw?(idxBattler)
            _, killInfoArray = worstDefensiveMatchupAgainstActiveFoes(battler)
            bestMoveChoices, = pbGetBestTrainerMoveChoices(battler, killInfoArray: killInfoArray)
            pbChooseMovesTrainer(idxBattler, bestMoveChoices)
        end
    end

    # Applies the side effects of a choice, whether made here or replayed.
    # Online, only one client would apply them, and they can take a synced roll, so neither does.
    # A replay of an online battle must match it.
    def pbEnemyCommandChosen(idxBattler)
        return if @battle.is_online?
        battler = @battle.battlers[idxBattler]
        return unless battler.boss? && @battle.choices[idxBattler][0] == :UseMove
        bossMovesChosen(battler, @battle.choices[idxBattler], battler.bossAI)
    end

    def logMoveChoices(user, choices)
        # Log the available choices
        logMsg = "[AI] Move choices for #{user.pbThis(true)} (#{user.index}): "
        choices.each_with_index do |c, i|
            logMsg += "#{user.getMoves[c[0]].name}=#{c[1]}"
            logMsg += " (target #{c[2]})" if c[2] >= 0
            logMsg += " [E]" if user.getMoves[c[0]].empoweredMove?
            logMsg += ", " if i < choices.length - 1
        end
        PBDebug.log(logMsg)
    end

    def resetPrecalculations
        @precalculatedChoices.clear
        @precalculatedDefensiveMatchup.clear
        @typeModCache.clear
    end

    # Online, each client predicts its own player's side, so this must not use up the shared rolls.
    def pbPredictChoiceByPlayer(idxBattler)
        return @battle.pbWithoutSyncedRandom { predictChoiceByPlayer(idxBattler) }
    end

    def predictChoiceByPlayer(idxBattler)
        user = @battle.battlers[idxBattler]
        bestMoveChoices, = pbGetBestTrainerMoveChoices(user)
        return [:None, 0, nil, -1] if bestMoveChoices.empty?
        switchChoice = pbDetermineSwitch(idxBattler)
        if switchChoice > -1
            moveChoice = safePivotChoice(user, bestMoveChoices)
            return [:SwitchOut, switchChoice, -1] unless moveChoice
        else
            moveChoice = bestMoveChoices.stable_sort_by { |choice| -choice[1] }[0]
        end
        moveIndex = moveChoice[0]
        return [:UseMove, moveIndex, user.getMoves[moveIndex], moveChoice[2]]
    end
end
