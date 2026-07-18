# Move-effect code must never call Array#sample directly - doing so bypasses
# BattleRandomSource and silently breaks VS Recorder/Cable Club replay
# determinism, exactly like Metronome did before BattleRandomSource existed
# (Plugins/Chasm Battle/Move Codes/Move_Codes_RandomMove.rb).
#
# Use `@battle.pbRandomSample(array)` from a PokeBattle_Move method, or
# `user.battle.pbRandomSample(array)` from a free function that only has a
# battler, instead of `array.sample`.
#
# Run with `ruby no_raw_sample_test.rb`.

require "minitest/autorun"

class NoRawSampleTest < Minitest::Test
  REPO_ROOT = File.expand_path("../..", __dir__)
  MOVE_CODES_DIR = File.join(REPO_ROOT, "Plugins", "Chasm Battle", "Move Codes")

  def test_move_codes_never_call_array_sample_directly
    offenders = []
    Dir.glob(File.join(MOVE_CODES_DIR, "**", "*.rb")).sort.each do |path|
      File.readlines(path).each_with_index do |line, i|
        next unless line =~ /\.sample\b/
        offenders << "#{path}:#{i + 1}: #{line.strip}"
      end
    end
    assert_empty offenders,
      "Found raw Array#sample call(s) in Move Codes - route through pbRandomSample " \
      "so record/replay stays in sync:\n#{offenders.join("\n")}"
  end
end
