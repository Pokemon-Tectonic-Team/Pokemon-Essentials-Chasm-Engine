# Shared chokepoint for a battle's non-random per-battler decisions: a move's
# mid-resolution choice (e.g. Metronome's rolled move) and a mid-round
# switch-in replacement choice (post-faint, U-turn/Baton Pass mid-round).
# Splits VS Recorder's record/replay logic and Cable Club's networked-peer
# logic into pluggable backends sharing the same hook shape, replacing both
# systems' previous ad hoc, independently-written handling (VS Recorder's old
# per-module pbSwitchInBetween overrides; Cable Club's :switch/:resolution_choice
# messages and PokeBattle_Move#pbChooseOption alias patch).
#
# Bulk command-phase choice recording (@choices, snapshotted once per whole
# command phase, incl. Cable Club's :choice/:battle_data messages) is NOT part
# of this abstraction - it's a whole-array snapshot, not a discrete per-battler
# decision point, so it stays as its own mechanism (PokeBattle_Recording.rb /
# PokeBattle_CableClub_AI#pbDefaultChooseEnemyCommand).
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

		# Hook for a move's mid-resolution "pick one of several options" prompt
		# (Move_Usage.rb#pbChooseOption) - a different shape from resolution_choice
		# above (full options list + live wait, not a (turn, phase)-indexed lookup),
		# since only a live network peer ever needs to intercept it. Backends that
		# don't care just run the caller's own default logic via the block.
		def choose_option(user, options, optionNames, prompt, replayed_choice, ai_default_index)
			yield
		end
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

	# Cable Club - keeps two live networked peers in lockstep. Both clients run
	# the same battle simulation, so a decision point is reached identically on
	# both sides; the only question is which side's is the "real" human choice
	# (send it) versus which side is waiting on the other's (receive it).
	class NetworkPeerBackend < Backend
		def initialize(battle)
			@battle = battle
		end

		# Mid-round replacement Pokémon. Player-owned: compute locally (the
		# generic nil return here falls through to pbSwitchInBetween's own live
		# computation), then send. Not player-owned: block until the opponent's
		# client reports its choice, short-circuiting the local computation.
		def switch_choice(battler_index)
			return nil if @battle.pbOwnedByPlayer?(battler_index)
			result = nil
			@battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
				case type
				when :switch
					@battle.pbCheckRngCalls(record)
					result = record.int
					true
				else
					raise CableClub::DesyncError, "Unknown message: #{type}"
				end
			end
			return result
		end

		def record_switch_choice(battler_index, choice)
			return unless @battle.pbOwnedByPlayer?(battler_index)
			@battle.pbSendBattleMessage(:switch) { |writer| writer.int(choice) }
		end

		# Moves like Fire For Effect and Elemental Crunch ask the user to pick
		# between several options mid-turn (outside the synced command phase).
		# The caller's own default (via the block) treats any battler not owned
		# by the local player as Trainer AI and just picks ai_default_index -
		# which is wrong online, since that "AI" battler is actually the
		# opponent's own Pokémon, being chosen for by a real person on their
		# client. So if it's ours, run the default (which prompts the local
		# player) then send the chosen index once known; if it's theirs, wait
		# for them to send theirs instead of guessing.
		def choose_option(user, options, optionNames, prompt, replayed_choice, ai_default_index)
			unless user.pbOwnedByPlayer?
				chosenIndex = nil
				@battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
					case type
					when :resolution_choice
						@battle.pbCheckRngCalls(record)
						chosenIndex = record.int
						true
					else
						raise CableClub::DesyncError, "Unknown message: #{type}"
					end
				end
				return options[chosenIndex]
			end
			chosen = yield
			@battle.pbSendBattleMessage(:resolution_choice) { |writer| writer.int(options.index(chosen)) }
			return chosen
		end
	end
end
