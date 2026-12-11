# A battle's stream of random rolls, in one of four modes:
# - :live_logging   - rolls and logs each roll (VS Recorder recording)
# - :replay         - returns the logged rolls in order (VS Recorder replay)
# - :live_unlogged  - rolls without logging
# - :network_replay - returns the server's raw values in order, each modulo x
#                     (Cable Club; the server can't know x in advance)
class BattleRandomSource
    attr_reader :log

    # @param rolls [Array, nil] collects each roll returned, which :replay can
    #   return again. Only :network_replay needs it, as its log holds the raw
    #   values, which a replay can't bound without each roll's x.
    def initialize(mode:, log: [], rolls: nil)
        @mode = mode
        @log = log
        @rolls = rolls
        @cursor = 0
    end

    def next(x)
        ret = case @mode
              when :live_logging
                  roll = rand(x) # rubocop:disable Chasm/RawRandom -- the live roll this source logs
                  @log.push(roll)
                  roll
              when :replay
                  @log[@cursor].tap { @cursor += 1 }
              when :live_unlogged
                  rand(x) # rubocop:disable Chasm/RawRandom -- the live roll for an unlogged battle
              when :network_replay
                  # Advanced before the mod, so reading past the end still counts as exhausted.
                  raw = @log[@cursor]
                  @cursor += 1
                  raw % x
              end
        @rolls&.push(ret)
        return ret
    end

    # How many logged values remain ahead of the cursor.
    def buffered_ahead
        return @log.length - @cursor
    end

    # True once a replaying source has been asked for more rolls than it has: a desync.
    def exhausted?
        return [:replay, :network_replay].include?(@mode) && @cursor > @log.length
    end

    # Picks an element with one roll, so the pick replays exactly. A one-element
    # array takes no roll, like pbRandom(1).
    def sample_from(array)
        return nil if array.empty?
        return array[0] if array.length == 1
        return array[self.next(array.length)]
    end
end
