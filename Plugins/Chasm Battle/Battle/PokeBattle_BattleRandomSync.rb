# pbRandom and pbRandomSample for a battle whose rolls come from @random_source,
# a BattleRandomSource.
module PokeBattle_BattleRandomSync
    def pbRandom(x)
        return super if @syncedRandomOff
        return 0 if x == 1 && x.is_a?(Integer) # A certain outcome takes no roll
        pbEnsureRandomAvailable(1)
        ret = @random_source.next(x)
        pbLogRandomRoll(ret)
        return ret
    end

    def pbRandomSample(array)
        return super if @syncedRandomOff
        pbEnsureRandomAvailable(1) if array.length > 1 # Fewer elements take no roll
        return @random_source.sample_from(array) { |roll| pbLogRandomRoll(roll) }
    end

    def pbWithoutSyncedRandom
        wasOff = @syncedRandomOff
        @syncedRandomOff = true
        return yield
    ensure
        @syncedRandomOff = wasOff
    end

    private

    # Hook: makes sure `count` values are buffered ahead of the cursor. Cable Club
    # waits for the server's; the replayer ends a cut-off recording
    # (PokeBattle_BattleReplayer::RecordingEndedError).
    def pbEnsureRandomAvailable(count); end

    # Hook: records diagnostics about a roll.
    def pbLogRandomRoll(result); end
end
