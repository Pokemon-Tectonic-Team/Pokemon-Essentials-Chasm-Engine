# Battle code must not call Array#sample directly when the pick affects a real,
# recordable/replayable battle outcome - doing so bypasses BattleRandomSource and
# silently breaks VS Recorder/Cable Club replay determinism, exactly like Metronome
# did before BattleRandomSource existed (Plugins/Chasm Battle/Move Codes/Move_Codes_RandomMove.rb).
#
# Use `@battle.pbRandomSample(array)` (or `battle.pbRandomSample(array)` /
# `pbRandomSample(array)` depending on scope), or `user.battle.pbRandomSample(array)`
# from a free function that only has a battler, instead of `array.sample`.
#
# A handful of existing `.sample` calls are legitimately exempt - they're gated
# behind `@autoTesting`/`battle.autoTesting` (a separate headless test mode, not
# part of any recorded/replayed battle), or are AI-only decision paths (AI move
# fallback, boss tiebreakers) that already get recomputed live on replay rather
# than logged, same as enemy switch-in AI choices. Those are listed in ALLOWLIST
# below by file + a distinctive snippet of the line, so an unrelated new
# `.sample` call in the same file still gets caught.
#
# Run with `ruby no_raw_sample_test.rb`.

require "minitest/autorun"

class NoRawSampleTest < Minitest::Test
  REPO_ROOT = File.expand_path("../..", __dir__)
  CHASM_BATTLE_DIR = File.join(REPO_ROOT, "Plugins", "Chasm Battle")
  CHASM_CABLE_CLUB_DIR = File.join(REPO_ROOT, "Plugins", "Chasm Cable Club")
  SCANNED_DIRS = [CHASM_BATTLE_DIR, CHASM_CABLE_CLUB_DIR].freeze

  ALLOWLIST = [
    # AI-only decision paths: recomputed live during replay, not logged (same
    # treatment as enemy switch-in AI choices) - fixing this fully belongs to
    # the BattleDecisionSync phase, not the RNG-source phase.
    ["AI/AI_Boss_Classes.rb", "results.keys.sample"], # PokeBattle_AI_GENESECT tiebreaker
    ["AI/AI_Move_Trainer.rb", "randomChoice = choices.sample"], # pbChooseMovesTrainer fallback
    ["AI/AI_Boss.rb", "return @fallback.sample"], # getFallbackMove
    ["Abilities/Ability Event Handlers/Other Triggers/OnItemActivatedAbilities.rb", "ally = valid_allies.sample"], # JUGGLING, only when !pbOwnedByPlayer?

    # autoTesting-gated: a separate headless test mode, not part of any
    # recorded/replayed battle.
    ["Abilities/Ability Event Handlers/Switching and Running/AbilitiesOnSwitchOut.rb", "battler.loseableItems.sample"], # CLUMSYKINESIS
    ["Abilities/Ability Event Handlers/Switching and Running/AbilitiesOnSwitchIn.rb", "validTypes.sample"], # FALSEFRONT
    ["Move/Move_Usage.rb", "options.sample if @battle.autoTesting"],
    ["Battle/Phases/Battle_Phase_Command.rb", "GameData::Move::DATA.values.sample"],
    ["Battle/Phases/Battle_Phase_Command.rb", "GameData::Item::DATA.values.sample"],
    ["Battle/Phases/Battle_Phase_Command.rb", "GameData::Species::DATA.keys.sample"],
    ["Battle/Battle_StartAndEnd.rb", "GameData::Avatar::DATA.values.sample"],

    # The pbRandomSample base implementation itself.
    ["Battle/PokeBattle_Misc.rb", "def pbRandomSample(array); return array.sample; end"],
  ].freeze

  def test_battle_code_never_calls_array_sample_directly_unless_allowlisted
    offenders = []
    SCANNED_DIRS.each do |dir|
      Dir.glob(File.join(dir, "**", "*.rb")).sort.each do |path|
        relative_path = path.sub("#{dir}/", "").sub("#{dir}\\", "")
        File.readlines(path).each_with_index do |line, i|
          next unless line =~ /\.sample\b/
          next if ALLOWLIST.any? { |allowed_path, snippet| relative_path == allowed_path && line.include?(snippet) }
          offenders << "#{path}:#{i + 1}: #{line.strip}"
        end
      end
    end
    assert_empty offenders,
      "Found raw Array#sample call(s) in Chasm Battle - route through pbRandomSample " \
      "so record/replay stays in sync (or add to ALLOWLIST if this is genuinely " \
      "autoTesting-only or an AI-only decision path):\n#{offenders.join("\n")}"
  end
end
