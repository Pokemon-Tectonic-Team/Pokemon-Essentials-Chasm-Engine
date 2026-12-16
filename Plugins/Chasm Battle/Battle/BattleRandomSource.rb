# A battle's stream of random rolls, in one of three modes:
# - :live_logging   - rolls and logs each roll (VS Recorder recording)
# - :replay         - returns the logged rolls in order (VS Recorder replay)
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
              when :network_replay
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

    # Picks an element with one roll, so the pick replays exactly, and yields the
    # roll. A one-element array takes no roll, like pbRandom(1).
    def sample_from(array)
        return nil if array.empty?
        return array[0] if array.length == 1
        roll = self.next(array.length)
        yield roll if block_given?
        return array[roll]
    end
end
