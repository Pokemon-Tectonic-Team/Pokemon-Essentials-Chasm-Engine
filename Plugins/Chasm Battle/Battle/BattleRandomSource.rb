# A battle's stream of random rolls, in one of two modes:
# - :live_logging - rolls and logs each roll (VS Recorder recording)
# - :replay       - returns the logged rolls in order (VS Recorder replay)
class BattleRandomSource
    attr_reader :log

    def initialize(mode:, log: [])
        @mode = mode
        @log = log
        @cursor = 0
    end

    def next(x)
        case @mode
        when :live_logging
            roll = rand(x)
            @log.push(roll)
            return roll
        when :replay
            return @log[@cursor].tap { @cursor += 1 }
        end
    end

    # How many logged values remain ahead of the cursor.
    def buffered_ahead
        return @log.length - @cursor
    end

    # Picks an element with one roll, so the pick replays exactly. A one-element
    # array takes no roll, like pbRandom(1).
    def sample_from(array)
        return nil if array.empty?
        return array[0] if array.length == 1
        return array[self.next(array.length)]
    end
end
