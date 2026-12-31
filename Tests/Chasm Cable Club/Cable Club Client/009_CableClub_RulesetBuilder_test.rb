require "tmpdir"
require_relative "../../support/test_helper"

# Building and editing LocalPresets/*.rules files through the PC's menus.
class CableClubRulesetBuilderTest < Minitest::Test
    FOLDER = CableClub::FOLDER_FOR_BATTLE_PRESETS

    # Each prompt takes the next of @answers: a menu, the start of the entry to pick, or :cancelMenu.
    def run(...)
        Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                stub(:pbMessage, method(:answer_message)) do
                    stub(:pbConfirmMessage, ->(text) { @shown.push(text) && @answers.shift }) do
                        stub(:pbMessageChooseNumber, method(:answer_number)) do
                            stub(:pbEnterText, ->(*) { @answers.shift }) { super }
                        end
                    end
                end
            end
        end
    end

    def setup
        @shown = []
        Dir.mkdir(FOLDER)
    end

    def answer_message(text, commands = nil, *)
        @shown.push(text)
        return unless commands

        wanted = @answers.shift
        return -1 if wanted == :cancelMenu

        commands.index { |command| command.start_with?(wanted) } || flunk("#{wanted} isn't in #{commands}")
    end

    # An answer of :cancelNumber gives what cancelling the number window returns, and :minNumber the lowest choice.
    def answer_number(_text, params)
        answer = @answers.shift
        answer.is_a?(Symbol) ? params.public_send(answer) : answer
    end

    def edit(builder, *answers)
        @answers = answers
        pbEditRuleset(builder)
    end

    def manage(*answers)
        @answers = answers
        pbManageCustomRulesets
    end

    def rules_with(*pokemon_rules)
        rules = PokemonOnlineRules.new.setNumberRange(1, 6)
        pokemon_rules.each { |rule| rules.addPokemonRule(*rule) }
        rules
    end

    def write(filename, name) = CableClub.write_rule_file(filename, [name, "x", rules_with])

    def test_a_new_ruleset_is_saved_with_what_was_chosen
        manage("New Ruleset", "Name", "Cup", "Description", "A cup", "Party Size", 2, 3, "Team Preview", 60,
            "Battle Mode", "Double", "Level Adjustment", "Fixed Level", "Use This", 50, "Save", "cup", "Back", "Cancel")

        assert_equal <<~RULES, File.read("#{FOLDER}/cup.rules")
            [Cup]
            Description = A cup
            TeamPreview = 60
            PartySize = 2,3
            LevelAdjustment = FixedLevelAdjustment,50
            BattleMode = Double
        RULES
    end

    def test_an_existing_ruleset_is_saved_back_to_its_file
        write("old.rules", "Old")
        manage("Edit Existing", "Old", "Name", "New", "Save", true, "Back", "Cancel")

        assert_equal([["New", "old.rules"]], CableClub.load_local_rules.map { |rule| [rule[0], rule[3]] })
    end

    def test_unreadable_files_are_named_on_entry
        File.write("#{FOLDER}/bad.rules", "[Bad]\n")
        stub(:echoln, nil) { CableClub.stub(:echoln, nil) { manage("Cancel") } }

        assert_equal "1 ruleset file(s) couldn't be read and were skipped: bad.rules", @shown.first
    end

    def test_opening_a_ruleset_warns_of_rules_this_game_lacks
        File.write("#{FOLDER}/new.rules", "[New]\nDescription = x\nPartySize = 1,6\nPokemonRules = NoSuchRestriction\n")
        write("old.rules", "Old")
        manage("Edit Existing", "Old", "Back", "Edit Existing", "New", "Back", "Cancel")

        warnings = @shown.grep(/doesn't have/)

        assert_equal ["This game doesn't have some of this ruleset's rules, so saving will remove them: NoSuchRestriction"],
            warnings
    end

    def test_a_height_limit_keeps_its_decimal_once_saved
        edit(RulesetBuilder.new("Cup", "x"), "Pokémon Rules", "Add Clause", "Height Limit", "Add This", 15, "Back", "Save", "cup", "Back")
        _name, _desc, rules = CableClub.load_rule_file("#{FOLDER}/cup.rules")

        assert_equal [[HeightRestriction, [:float, 1.5]]], rules.rules_hash[:pokemon]
    end

    def test_leaving_after_adding_a_rule_asks_before_discarding_it
        edit(RulesetBuilder.new("Cup", "x"), "Pokémon Rules", "Add Clause", "No Legendaries", "Add This", "Back", "Back", true)

        assert_equal "Discard unsaved changes?", @shown.last
    end

    def test_leaving_after_removing_a_rule_asks_before_discarding_the_change
        rules = rules_with([NoLegendaryRestriction])
        edit(RulesetBuilder.new("Cup", "x", rules), "Pokémon Rules", "No Legendaries", "Remove", "Back", "Back", true)

        assert_equal "Discard unsaved changes?", @shown.last
    end

    def test_leaving_an_unchanged_ruleset_asks_nothing
        saved = edit(RulesetBuilder.new("Cup", "x"), "Back")

        assert_equal [nil, 1], [saved, @shown.length]
    end

    def test_a_removed_rule_no_longer_applies_and_the_others_do
        rules = rules_with([MaximumLevelRestriction, 50], [MinimumLevelRestriction, 10])
        rules.addTeamRule(SpeciesClause)
        @answers = ["Remove"]
        pbEditExistingClauseEntry(rules, :pokemon, 0, "Maximum Level (50)")
        applied = %i[@pokemonRules @teamRules].map { |name| rules.ruleset.instance_variable_get(name).map(&:class) }

        assert_equal [[MinimumLevelRestriction], [SpeciesClause]], applied
        assert_equal [[[MinimumLevelRestriction, [:int, 10]]], [[SpeciesClause]]], rules.rules_hash.values_at(:pokemon, :team)
    end

    def test_a_ban_list_takes_every_species_picked
        create_species(id: :MEW)
        create_species(id: :MEWTWO)
        picks = %i[MEWTWO MEW]
        @answers = ["Add Another", "Done"]
        args = stub(:pbChooseSpeciesList, -> { picks.shift }) { pbPromptClauseArgs(BannedSpeciesRestriction) }

        assert_equal %i[MEWTWO MEW], args
    end

    def test_a_species_picked_twice_is_listed_once
        create_species(id: :MEW)
        create_species(id: :MEWTWO)
        picks = %i[MEW MEWTWO MEW]
        @answers = ["Add Another", "Add Another", "Done"]
        args = stub(:pbChooseSpeciesList, -> { picks.shift }) { pbPromptClauseArgs(BannedSpeciesRestriction) }

        assert_equal [%i[MEW MEWTWO], "So far: Mew, Mewtwo"], [args, @shown.last.lines.last]
    end

    def test_cancelling_the_first_pick_adds_no_rule
        rules = rules_with
        @answers = ["Species Ban-List", "Add This", "Back"]
        stub(:pbChooseSpeciesList, nil) { pbAddClause(rules, :addPokemonRule, PokemonRuleMetadata.classes) }

        assert_empty rules.rules_hash[:pokemon]
    end

    def test_cancelling_a_number_prompt_backs_out_of_the_clause
        @answers = [:cancelNumber] * 3
        args = [TotalLevelRestriction, MaximumLevelRestriction, HeightRestriction].map { |klass| pbPromptClauseArgs(klass) }

        assert_equal [nil, nil, nil], args
    end

    def test_cancelling_either_party_size_prompt_changes_neither_size
        sizes = [[:cancelNumber], [3, :cancelNumber]].map do |answers|
            rules = PokemonOnlineRules.new.setNumberRange(2, 4)
            @answers = answers
            pbEditPartySize(rules)
            [rules.ruleset.minLength, rules.ruleset.maxLength, @answers]
        end

        assert_equal [[2, 4, []]] * 2, sizes
    end

    def test_cancelling_the_team_preview_prompt_keeps_its_length
        rules = rules_with
        rules.setTeamPreview(1200)
        @answers = [:cancelNumber]
        pbEditTeamPreview(rules)

        assert_equal 1200, rules.team_preview
    end

    def test_the_lowest_number_of_a_prompt_can_be_chosen
        @answers = [:minNumber] * 3
        args = [TotalLevelRestriction, MaximumLevelRestriction, HeightRestriction].map { |klass| pbPromptClauseArgs(klass) }

        assert_equal [[0], [1], [0.1]], args
    end

    def test_a_ruleset_missing_a_required_part_is_not_saved
        builders = [RulesetBuilder.new, RulesetBuilder.new("Cup"), RulesetBuilder.new("Cup", "x", PokemonOnlineRules.new)]
        saved = builders.map { |builder| pbSaveRuleset(builder, false) }

        assert_equal [false] * 3, saved
        assert_equal ["Give this ruleset a name first.", "Give this ruleset a description first.", "Set a party size first."], @shown
        assert_empty Dir.children(FOLDER)
    end

    def test_a_ruleset_that_cannot_be_written_says_why
        @answers = ["cup"]
        saved = pbSaveRuleset(RulesetBuilder.new("Cup", "two\nlines"), false)

        assert_equal [false, "This ruleset can't be saved: line break in \"two\nlines\""], [saved, @shown.last]
    end

    def test_another_file_is_only_overwritten_when_confirmed
        write("taken.rules", "Taken")
        @answers = ["taken", false]
        saved = pbSaveRuleset(RulesetBuilder.new("Cup", "x", nil, "cup.rules"), true)

        assert_equal [false, ["Taken"]], [saved, CableClub.load_local_rules.map(&:first)]
    end

    def test_long_menu_text_is_cut_to_twenty_characters
        assert_equal(["a" * 20, "#{'a' * 17}..."], ["a" * 20, "a" * 21].map { |text| pbTruncateForMenu(text) })
    end

    def test_backing_out_of_choosing_a_ruleset_returns_to_the_first_menu
        write("cup.rules", "Cup")
        manage("Edit Existing", :cancelMenu, "Cancel")

        assert_equal ["What do you want to do with custom rulesets?", "Edit which ruleset?",
                      "What do you want to do with custom rulesets?"], @shown
    end

    def test_an_empty_name_or_description_keeps_the_old_one
        builder = RulesetBuilder.new("Cup", "x")
        edit(builder, "Name", "", "Description", "", "Back")

        assert_equal %w[Cup x], [builder.name, builder.description]
    end

    def test_a_team_rule_is_added_to_the_team_rules
        builder = RulesetBuilder.new("Cup", "x")
        edit(builder, "Team Rules", "Add Clause", "Species Clause", "Add This", "Back", "Back", true)

        assert_equal [[], [[SpeciesClause]]], builder.rules.rules_hash.values_at(:pokemon, :team)
    end

    def test_keeping_unsaved_changes_returns_to_the_ruleset
        builder = RulesetBuilder.new("Cup", "x")
        edit(builder, "Name", "New", "Back", false, "Name", "Newer", "Back", true)

        assert_equal "Newer", builder.name
    end

    def test_leaving_after_a_failed_save_returns_nothing
        assert_nil edit(RulesetBuilder.new, "Save", "Back")
    end

    def test_save_as_makes_a_second_file_unless_no_name_is_typed
        write("cup.rules", "Cup")
        saved = ["", "copy"].map do |typed|
            edit(RulesetBuilder.new("Cup", "x", rules_with, "cup.rules"), "Save As", typed, "Back")&.last
        end

        assert_equal [nil, "copy.rules"], saved
        assert_equal ["copy.rules", "cup.rules"], Dir.children(FOLDER).sort
    end

    def test_declining_to_overwrite_leaves_the_file_as_it_was
        write("cup.rules", "Old")
        @answers = [false]
        saved = pbSaveRuleset(RulesetBuilder.new("New", "x", rules_with, "cup.rules"), false)

        assert_equal [false, ["Old"]], [saved, CableClub.load_local_rules.map(&:first)]
    end

    def test_cancelling_the_battle_mode_keeps_it
        rules = rules_with.setBattleMode("double")
        @answers = [:cancelMenu]
        pbEditBattleMode(rules)

        assert_equal "double", rules.battle_mode
    end

    # Out of the list, out of an adjustment's details, and out of its number prompt.
    def test_backing_out_of_the_level_adjustment_keeps_it
        rules = rules_with.setLevelAdjustment(FixedLevelAdjustment, 50)
        @answers = ["Level Cap", "Back", "Level Cap", "Use This", :cancelNumber, "Back"]
        pbEditLevelAdjustment(rules)

        assert_equal [[FixedLevelAdjustment, [:int, 50]], []], [rules.rules_hash[:level_adjust], @answers]
    end

    def test_the_level_adjustment_can_be_removed
        rules = rules_with.setLevelAdjustment(FixedLevelAdjustment, 50)
        @answers = ["None"]
        pbEditLevelAdjustment(rules)

        assert_nil rules.rules_hash[:level_adjust]
    end

    def test_backing_out_of_a_rule_s_details_neither_adds_nor_removes_it
        rules = rules_with([NoLegendaryRestriction])
        @answers = ["No Held Items", "Back", "Back"]
        pbAddClause(rules, :addPokemonRule, PokemonRuleMetadata.classes)
        @answers = ["Back"]
        pbEditExistingClauseEntry(rules, :pokemon, 0, "No Legendaries")

        assert_equal [[NoLegendaryRestriction]], rules.rules_hash[:pokemon]
    end

    def test_item_and_move_lists_use_their_own_pickers
        create_item(id: :LEFTOVERS)
        create_move(id: :TACKLE)
        @answers = %w[Done Done]
        args = stub(:pbListScreen, :LEFTOVERS) do
            stub(:pbChooseMoveList, :TACKLE) do
                [BannedItemRestriction, BannedMoveRestriction].map { |klass| pbPromptClauseArgs(klass) }
            end
        end

        assert_equal [[:LEFTOVERS], [:TACKLE]], args
    end

    def test_cancelling_a_clause_discards_what_was_picked
        create_species(id: :MEW)
        @answers = ["Cancel Clause"]

        assert_nil(stub(:pbChooseSpeciesList, :MEW) { pbPromptClauseArgs(BannedSpeciesRestriction) })
    end

    def test_a_typed_file_name_is_cleaned_before_saving
        typed = ["cup.rules", "Big.RULES", "../out", "big cup", "..", "?!"]
        saved = typed.map do |name|
            @answers = [name, true]
            builder = RulesetBuilder.new("Cup", "x", rules_with)
            pbSaveRuleset(builder, true)
            builder.filename
        end

        assert_equal ["cup.rules", "Big.rules", "out.rules", "big_cup.rules", "ruleset.rules", "ruleset.rules"], saved
        assert_equal ["Big.rules", "big_cup.rules", "cup.rules", "out.rules", "ruleset.rules"], Dir.children(FOLDER).sort
        assert_equal [FOLDER], Dir.children(".")
    end
end
