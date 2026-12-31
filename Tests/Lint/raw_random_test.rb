require_relative "../support/test_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

# RuboCop runs in a subprocess, through the repo's .rubocop.yml: loading it here would replace the
# game's String#blank? with its own for every test.
class RawRandomTest < Minitest::Test
    REPO = File.expand_path("../..", __dir__)

    # Battle code: every file outside ai/.
    SOURCES = {
        sample: "choice = choices.sample\n",
        sample_with_count: "picks = choices.sample(2)\n",
        safe_navigation: "choice = choices&.sample\n",
        chained: "id = GameData::Avatar::DATA.values.sample.id\n",
        shuffle: "party = party.shuffle\n",
        shuffle_in_place: "party.shuffle!\n",
        rand: "roll = rand(16)\n",
        kernel_rand: "roll = Kernel.rand(16)\n",
        random_rand: "roll = ::Random.rand(16)\n",
        srand: "srand(1)\n",
        random_new: "rng = Random.new(1)\n",
        synced: "choice = @battle.pbRandomSample(choices)\nroll = @battle.pbRandom(16)\n",
        receiverless_sample: "choice = sample\n",
        other_rand: "roll = @source.rand(16)\nroll = Battle::Random.rand(16)\n",
        other_new: "pkmn = Pokemon.new(:PIKACHU, 5)\n",
        in_a_comment: "# never call choices.sample or rand here\n",
        disabled: "choice = choices.sample # rubocop:disable Chasm/RawRandom -- before the battle\n",
        auto_testing_if: "if battle.autoTesting\n    choice = choices.sample\nend\n",
        auto_testing_modifier: "return options.sample if @battle.autoTesting\n",
        auto_testing_ivar: "x = @autoTesting ? rand(3) : 0\n",
        auto_testing_and: "if battle.autoTesting && choices.any?\n    choice = choices.sample\nend\n",
        auto_testing_elsif: "if choices.one?\n    choice = choices[0]\nelsif battle.autoTesting\n    choice = choices.sample\nend\n",
        auto_testing_unless_else: "unless battle.autoTesting\n    choice = choices[0]\nelse\n    choice = choices.sample\nend\n",
        not_auto_testing_branch: "if battle.autoTesting\n    choice = choices[0]\nelse\n    choice = choices.sample\nend\n",
        not_auto_testing_or: "if battle.autoTesting || choices.any?\n    choice = choices.sample\nend\n",
        not_auto_testing_negated: "if !battle.autoTesting\n    choice = choices.sample\nend\n",
        ai_method: "def getEffectScore(user, target)\n    score = choices.sample\n    score += @battle.pbRandom(2)\nend\n",
        other_method: "def pbEffectGeneral(user)\n    score = choices.sample\n    score += @battle.pbRandom(2)\nend\n",
        ai_flag: "def numberOfHits(user, checkingForAI = false)\n    if checkingForAI\n        hits = @battle.pbRandom(2) + rand(2)\n    " \
                 "else\n        hits = @battle.pbRandom(2) + rand(2)\n    end\nend\n",
        ai_flag_unless: "def proc_chance(aiCheck)\n    return @battle.pbRandom(2) unless aiCheck\n    return rand(2) if aiCheck && chance > 0\nend\n",
    }.freeze

    # AI code: files in ai/.
    AI_SOURCES = {
        ai_raw: "def pbAIRandom(x); return rand(x); end\nchoice = @fallback.sample\n",
        ai_source: "roll = @battle.pbRandom(16)\nchoice = battle.pbRandomSample(choices)\n",
        ai_effect_hook: "@beginBattle.push(proc { |user, battle|\n    item = items.sample\n})\n",
        ai_effect_hook_source: "@beginTurn.push(proc do |user, battle, turn|\n    item = battle.pbRandomSample(items)\nend)\n",
        ai_other_proc: "@decidedOnMove[:TACKLE] = proc { |move, user, targets, battle|\n    target = targets.sample\n}\n",
    }.freeze

    # Each source's offenses as [line, column, message] counted from 1, keyed by name, from one run
    # under config.
    def self.offenses_in(dir, config)
        command = ["bundle", "exec", "rubocop", "--config", config, "--only", "Chasm/RawRandom", "--cache", "false",
                   "--format", "json", dir]
        stdout, stderr, status = Open3.capture3(*command, chdir: REPO)
        raise "RuboCop exited #{status.exitstatus}: #{stderr}" if status.exitstatus > 1

        JSON.parse(stdout)["files"].to_h do |file|
            found = file["offenses"].map { |offense| [*offense["location"].values_at("line", "column"), offense["message"]] }
            [File.basename(file["path"], ".rb").to_sym, found]
        end
    end

    # The sources' offenses under a config applying the cop to every file, with ai/ as AI code, and
    # under the repo's own, which applies it only to battle and Cable Club code.
    def self.results
        @results ||= Dir.mktmpdir do |dir|
            FileUtils.mkdir(File.join(dir, "ai"))
            SOURCES.each { |name, source| File.binwrite(File.join(dir, "#{name}.rb"), source) }
            AI_SOURCES.each { |name, source| File.binwrite(File.join(dir, "ai", "#{name}.rb"), source) }
            unscoped = File.join(dir, "unscoped.yml")
            File.write(unscoped, <<~YAML)
                inherit_from: #{File.join(REPO, '.rubocop.yml').to_json}
                Chasm/RawRandom:
                    Include:
                        - "**/*.rb"
                    AIInclude:
                        - "**/ai/*.rb"
            YAML
            { unscoped: offenses_in(dir, unscoped), repo: offenses_in(dir, File.join(REPO, ".rubocop.yml")) }
        end
    end

    def found(name) = self.class.results[:unscoped].fetch(name)
    def offenses(name) = found(name).map { |line, column, _| [line, column] }
    def flagged(names) = names.select { |name| offenses(name).any? }

    def test_flags_sample_with_or_without_a_count_or_safe_navigation
        assert_equal([[[1, 18]], [[1, 17]], [[1, 19]], [[1, 36]]], %i[sample sample_with_count safe_navigation chained].map { |name| offenses(name) })
    end

    def test_flags_shuffle_and_shuffle_in_place
        assert_equal([[[1, 15]], [[1, 7]]], %i[shuffle shuffle_in_place].map { |name| offenses(name) })
    end

    def test_flags_rubys_rand_srand_and_random_new
        names = %i[rand kernel_rand random_rand srand random_new]

        assert_equal names, flagged(names)
    end

    def test_names_the_call_in_the_message
        messages = %i[shuffle random_rand random_new].map { |name| found(name).first.last }

        assert_equal(["`shuffle`", "`rand`", "`Random.new`"], messages.map { |message| message[/`[^`]+`/] })
    end

    def test_leaves_the_battles_random_source_and_other_receivers
        assert_empty flagged(%i[synced receiverless_sample other_rand other_new in_a_comment])
    end

    def test_an_inline_disable_allows_a_call
        assert_empty offenses(:disabled)
    end

    def test_allows_rubys_generator_where_autotesting_is_true
        assert_empty flagged(%i[auto_testing_if auto_testing_modifier auto_testing_ivar auto_testing_and auto_testing_elsif auto_testing_unless_else])
    end

    def test_flags_branches_where_autotesting_may_be_false
        names = %i[not_auto_testing_branch not_auto_testing_or not_auto_testing_negated]

        assert_equal names, flagged(names)
    end

    def test_allows_rubys_generator_in_ai_code
        assert_empty offenses(:ai_raw)
    end

    def test_flags_the_battles_random_source_in_ai_code_and_suggests_pb_ai_random
        assert_equal [[1, 16], [2, 17]], offenses(:ai_source)
        assert_includes found(:ai_source).first.last, "pbAIRandom"
    end

    def test_treats_a_boss_effect_hook_as_battle_code
        assert_equal([[[2, 18]], []], %i[ai_effect_hook ai_effect_hook_source].map { |name| offenses(name) })
    end

    def test_treats_other_ai_procs_as_ai_code
        assert_empty offenses(:ai_other_proc)
    end

    def test_treats_an_ai_method_as_ai_code
        assert_equal([[[3, 22]], [[2, 21]]], %i[ai_method other_method].map { |name| offenses(name) })
    end

    # Line 3 is the checkingForAI branch, line 5 the battle one: each flags the other generator.
    def test_treats_the_branch_an_ai_flag_takes_as_ai_code
        assert_equal [[3, 24], [5, 38]], offenses(:ai_flag)
    end

    def test_reads_an_ai_flag_through_unless_and_and
        assert_empty offenses(:ai_flag_unless)
    end

    def test_the_repo_config_checks_only_battle_and_cable_club_code
        assert_empty self.class.results[:repo].fetch(:sample)
    end
end
