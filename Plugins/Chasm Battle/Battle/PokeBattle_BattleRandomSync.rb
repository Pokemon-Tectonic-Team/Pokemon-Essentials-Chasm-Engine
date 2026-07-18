# Shared pbRandom/pbRandomSample shape for anything backed by a BattleRandomSource
# (@random_source): skip consuming/logging a roll for a guaranteed x==1 outcome,
# otherwise pull from the source, then let the includer record its own diagnostics
# and (for network-fed sources) ensure enough values are buffered first.
module PokeBattle_BattleRandomSync
	def pbRandom(x)
		return 0 if x == 1 && x.is_a?(Integer) # Don't consume/log a roll for a certain outcome
		pbEnsureRandomAvailable(1)
		ret = @random_source.next(x)
		pbLogRandomRoll(ret)
		return ret
	end

	def pbRandomSample(array)
		pbEnsureRandomAvailable(1) if array.length > 1 # sample_from is a single roll; nothing to buffer for 0/1 elements
		return @random_source.sample_from(array)
	end

	private

	# Hook: block until at least `count` more values are buffered ahead of the cursor.
	# No-op by default - only a network-fed source (Cable Club) needs it.
	def pbEnsureRandomAvailable(count); end

	# Hook: record diagnostics about a roll. No-op by default.
	def pbLogRandomRoll(result); end
end
