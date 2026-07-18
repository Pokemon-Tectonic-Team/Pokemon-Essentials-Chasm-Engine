# Shared chokepoint for a battle's random-roll stream, usable in three modes:
# - :live_logging - roll for real and append every roll to the log (VS Recorder record, future Cable Club server)
# - :replay        - consume previously logged rolls in order instead of rolling (VS Recorder replay, future Cable Club clients)
# - :live_unlogged - roll for real with no log kept (plain single-player battles)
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
			ret = rand(x)
			@log.push(ret)
			return ret
		when :replay
			ret = @log[@cursor]
			@cursor += 1
			return ret
		when :live_unlogged
			return rand(x)
		end
	end

	# Entries appended to the log since the given cursor position, for incremental transmission.
	def drain_since(cursor)
		return @log[cursor..-1] || []
	end

	# True once a :replay source has been asked for more rolls than were ever logged - a desync signal.
	def exhausted?
		return @mode == :replay && @cursor > @log.length
	end

	# Reservoir-samples one element of array through this source's roll stream, so the choice
	# stays sync-safe across live/replay instead of relying on Ruby's own Array#sample RNG.
	def sample_from(array)
		return nil if array.empty?
		chosen = array[0]
		(1...array.length).each do |i|
			chosen = array[i] if self.next(i + 1) == 0
		end
		return chosen
	end
end
