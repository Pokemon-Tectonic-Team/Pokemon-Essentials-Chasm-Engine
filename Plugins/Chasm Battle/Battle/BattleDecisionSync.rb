# Shared chokepoint for a battle's non-random per-battler decisions: a move's
# mid-resolution choice (e.g. Metronome's rolled move) and a mid-round
# switch-in replacement choice (post-faint, U-turn/Baton Pass mid-round).
# Splits VS Recorder's record/replay logic into pluggable backends so a
# future Cable Club NetworkPeerBackend can share the same hook shape instead
# of the ad hoc :choice/:switch/:resolution_choice message handling it uses
# today.
#
# Bulk command-phase choice recording (@choices, snapshotted once per whole
# command phase) is NOT part of this abstraction - it's a whole-array
# snapshot, not a discrete per-battler decision point, so it stays as its
# own mechanism in PokeBattle_Recording.rb.
module BattleDecisionSync
	# Fixed slot for the resolution choice within a command-phase choice tuple
	# ([:UseMove, moveIdx, moveObj, target, ...]). Index 4 is already claimed
	# by the move's calculated priority (Battle_Action_AttacksPriority.rb:189,
	# `@choices[b.index][4] = pri`), set whenever `pbPriority` runs - which can
	# happen before `recordChoices` clones the tuple, so the tuple isn't
	# reliably 4 elements long at that point. Assigning to a fixed index
	# (rather than `.push`ing / trusting the tuple's length) avoids colliding
	# with priority regardless of whether it was computed yet.
	RESOLUTION_CHOICE_INDEX = 5

	class Backend
		def resolution_choice(battler_index, turn, phase); return nil; end
		def record_resolution_choice(battler_index, turn, phase, choice); end

		def switch_choice(battler_index); return nil; end
		def record_switch_choice(battler_index, choice); end
	end

	# No-op backend for ordinary (non-recorded, non-replayed) battles.
	class LiveBackend < Backend; end

	# VS Recorder record pass - appends into the arrays that get Marshal-dumped to disk.
	class LogSinkBackend < Backend
		def initialize(recorded_choices:, recorded_switches:)
			@recorded_choices = recorded_choices
			@recorded_switches = recorded_switches
		end

		def record_resolution_choice(battler_index, turn, phase, choice)
			return if @recorded_choices[turn][battler_index].length < phase
			@recorded_choices[turn][battler_index][phase - 1] ||= []
			@recorded_choices[turn][battler_index][phase - 1][RESOLUTION_CHOICE_INDEX] = choice
		end

		def record_switch_choice(battler_index, choice)
			(@recorded_switches[battler_index] ||= []).push(choice)
		end
	end

	# VS Recorder replay pass - reads back from the loaded arrays.
	class LogSourceBackend < Backend
		def initialize(recorded_choices:, recorded_switches:)
			@recorded_choices = recorded_choices
			@recorded_switches = recorded_switches
		end

		def resolution_choice(battler_index, turn, phase)
			tuple_list = @recorded_choices[turn][battler_index]
			choice = tuple_list.nil? ? nil : tuple_list[phase - 1]
			return nil if choice.nil?
			return choice[RESOLUTION_CHOICE_INDEX]
		end

		def switch_choice(battler_index)
			queue = @recorded_switches[battler_index]
			return nil if queue.nil? || queue.empty?
			return queue.shift
		end
	end
end
