# pbRandom and pbRandomSample for a battle whose rolls come from @random_source,
# a BattleRandomSource.
module PokeBattle_BattleRandomSync
    def pbRandom(x)
        return super if @syncedRandomOff
        return 0 if x == 1 && x.is_a?(Integer) # A certain outcome takes no roll
        ret = @random_source.next(x)
        pbLogRandomRoll(ret)
        return ret
    end

    def pbRandomSample(array)
        return super if @syncedRandomOff
        return @random_source.sample_from(array)
    end

    def pbWithoutSyncedRandom
        wasOff = @syncedRandomOff
        @syncedRandomOff = true
        return yield
    ensure
        @syncedRandomOff = wasOff
    end

    private

    # Hook: records diagnostics about a roll.
    def pbLogRandomRoll(result); end
end
