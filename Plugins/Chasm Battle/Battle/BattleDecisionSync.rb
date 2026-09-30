# Shared chokepoint for a battle's non-random per-battler decisions: a move's
# mid-resolution choice (e.g. Metronome's rolled move) and a mid-round
# switch-in replacement choice (post-faint, U-turn/Baton Pass mid-round).
# Splits VS Recorder's record/replay logic and Cable Club's networked-peer
# logic into pluggable backends sharing the same hook shape, replacing both
# systems' previous ad hoc, independently-written handling (VS Recorder's old
# per-module pbSwitchInBetween overrides; Cable Club's :switch/:resolution_choice
# messages and PokeBattle_Move#pbChooseOption alias patch).
#
# Command-phase choices (the move/switch/item each battler picks per command
# phase) go through command_choice/record_command_choice.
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

		# Called from pbCommandPhaseLoop's AI branch for each AI-controlled
		# battler; a non-nil return is used as that battler's choice instead of
		# running the AI. `phase` is @commandPhasesThisRound + 1, which matches
		# the value @commandPhasesThisRound holds during that round's attack
		# phase, so it lines up with resolution_choice's numbering.
		def command_choice(battler_index, turn, phase); return nil; end
		def record_command_choice(battler_index, turn, phase, choice); end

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

		# Index 2 holds the move object, which isn't Marshal-safe; replay
		# restores it from the move index.
		def record_command_choice(battler_index, turn, phase, choice)
			clone = choice.nil? ? nil : choice.clone.tap { |c| c[2] = nil }
			@recorded_choices[turn][battler_index][phase - 1] = clone
		end
	end

	# VS Recorder replay pass - reads back from the loaded arrays.
	class LogSourceBackend < Backend
		def initialize(battle:, recorded_choices:, recorded_switches:)
			@battle = battle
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

		def command_choice(battler_index, turn, phase)
			tuple_list = @recorded_choices[turn][battler_index]
			return nil if tuple_list.nil?
			choice = tuple_list[phase - 1]
			if choice && choice[0] == :UseMove
				choice[2] = (choice[1] == -1) ? @battle.struggle : @battle.battlers[battler_index].moves[choice[1]]
			end
			return choice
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

		# Choices are exchanged in one batch per command phase. Only the call for
		# the last of the opponent's battlers does any networking: it sends all of
		# our battlers' choices, which the player has already picked because
		# PokeBattle_CableClub#pbCommandPhase runs pbCommandPhaseLoop(true) first.
		# It then writes the opponent's choices straight into @battle.choices,
		# returning the one for the battler asked about. Earlier calls return nil.
		def command_choice(battler_index, turn, phase)
			their_indices = @battle.pbGetOpposingIndicesInOrder(0).reverse
			return nil unless battler_index == their_indices.last
			# Sort ascending so both clients assign choices to matching battlers.
			# In 2v1 (after avatar summoning), pbGetOpposingIndicesInOrder returns [0,2]
			# and reversing it gives [2,0], but the receiver expects ascending order [0,2].
			# Sorting is equivalent to .reverse for 2v2 ([2,0]→[0,2]) while also being
			# correct for 2v1 ([0,2]→[0,2]).
			our_indices = @battle.pbGetOpposingIndicesInOrder(1).sort
			# TODO: patch this up to be index agnostic.
			# Would work fine if restricted to single/double battles
			target_order = CableClub::pokemon_target_order(@battle.client_id)
			@battle.pbSendBattleMessage(:battle_data) do |writer|
				writer.sym(:mechanic)
				mega = @battle.megaEvolution[0][0]
				mega ^= 1 if mega >= 0
				writer.int(mega)
				our_indices.each do |our_index|
					writer.sym(:choice)
					writer.sym(@battle.choices[our_index][0])
					writer.int(@battle.choices[our_index][1])
					move = !!@battle.choices[our_index][2]
					writer.nil_or(:bool, move)
					# -1 invokes the RNG, out of order (somehow?!) which causes desync.
					# But this is a single battle, so the only possible choice is the foe.
					if @battle.singleBattle? && @battle.choices[our_index][3] == -1
						@battle.choices[our_index][3] = their_indices[0]
					end
					our_target = @battle.choices[our_index][3]
					their_target = target_order[our_target] rescue our_target
					writer.int(their_target)
				end
			end
			remaining = their_indices.dup
			result = nil
			@battle.pbWaitForMessage(status_text: "Waiting") do |type, record|
				case type
				when :battle_data
					@battle.pbCheckRngCalls(record)
					loop do
						case (t = record.sym)
						when :mechanic
							@battle.megaEvolution[1][0] = record.int
						when :choice
							their_index = remaining.shift
							partner_pkmn = @battle.battlers[their_index]
							sym = record.sym
							idx = record.int
							move = record.nil_or(:bool)
							move = (idx < 0) ? @battle.struggle : partner_pkmn.getMoves[idx] if move
							target = record.int
							choice = [sym, idx, move, target]
							if their_index == battler_index
								result = choice
							else
								@battle.choices[their_index] = choice
							end
							break if remaining.empty?
						else
							raise CableClub::DesyncError, "Unknown message: #{t}"
						end
					end
					true
				else
					raise CableClub::DesyncError, "Unknown message: #{type}"
				end
			end
			return result
		end
	end
end
