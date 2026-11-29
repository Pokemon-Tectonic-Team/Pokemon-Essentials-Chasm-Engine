# Shared chokepoint for a battle's random-roll stream, usable in four modes:
# - :live_logging   - roll for real and append every roll to the log (VS Recorder record)
# - :replay         - consume previously logged rolls in order instead of rolling, unmodified (VS Recorder replay)
# - :live_unlogged  - roll for real with no log kept (plain single-player battles)
# - :network_replay - consume raw high-entropy values pushed by a remote peer, modding each by x locally
#                      (Cable Club - the remote side can't know x in advance, so it ships raw randomness)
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
			ret = rand(x) # rubocop:disable Chasm/RawRandom -- the live roll this source logs
			@log.push(ret)
			return ret
		when :replay
			ret = @log[@cursor]
			@cursor += 1
			return ret
		when :live_unlogged
			return rand(x) # rubocop:disable Chasm/RawRandom -- the live roll for an unlogged battle
		when :network_replay
			# Advance the cursor before modding, so a run-past-the-end (nil % x, raising
			# below) still registers as exhausted rather than silently not counting.
			raw = @log[@cursor]
			@cursor += 1
			return raw % x
		end
	end

	# Entries appended to the log since the given cursor position, for incremental transmission.
	def drain_since(cursor)
		return @log[cursor..-1] || []
	end

	# How many more logged values are available ahead of the cursor without needing to fetch/roll
	# more - lets a network-fed source (Cable Club) check headroom before it needs to request more.
	def buffered_ahead
		return @log.length - @cursor
	end

	# True once a replay-style source has been asked for more rolls than were ever logged/received - a desync signal.
	def exhausted?
		return [:replay, :network_replay].include?(@mode) && @cursor > @log.length
	end

	# Picks one element of array through this source's roll stream (a single index
	# roll), so the choice stays sync-safe across live/replay/network_replay instead
	# of relying on Ruby's own Array#sample RNG. A single-element array is returned
	# with no roll consumed, matching pbRandom's x==1 shortcut (there's nothing to
	# decide, so nothing should be logged).
	#
	# Breaking change: earlier versions used reservoir sampling here (array.length-1
	# rolls). Any VS Recorder .rec file predating this change that includes a
	# pbRandomSample call will desync on replay.
	def sample_from(array)
		return nil if array.empty?
		return array[0] if array.length == 1
		return array[self.next(array.length)]
	end
end
