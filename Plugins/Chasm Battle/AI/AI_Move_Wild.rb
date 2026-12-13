class PokeBattle_AI
    def pbChooseMovesWild(idxBattler)
        battler = @battle.battlers[idxBattler]
        moves = battler.getMoves
        # Use move 0 (the first) on turn 1
        startIndex = (battler.turnCount - 1) % moves.length
        moves.length.times do |i|
            moveIndex = (startIndex + i) % moves.length
            if @battle.pbRegisterMove(idxBattler, moveIndex, false)
                return
            end
        end
        @battle.pbAutoChooseMove(idxBattler)
    end
end
