# Builds and edits LocalPresets/*.rules files. Opened from the Cable Club PC,
# not after connecting, so no partner waits on it.

# A ruleset being edited, with the name, description and filename that
# PokemonOnlineRules doesn't hold. A new one starts as Free For All, since a
# party size of 0 can't be saved.
class RulesetBuilder
    attr_accessor :name, :description, :rules, :filename

    def initialize(name = "", description = "", rules = nil, filename = nil)
        @name        = name
        @description = description
        @filename    = filename
        if rules
            @rules = rules
        else
            @rules = PokemonOnlineRules.new
            @rules.setTeamPreview(30)
            @rules.setNumberRange(1, 6)
        end
        mark_saved!
    end

    # Everything that is saved, so dirty? can compare against the last save. The rule lists
    # are copied, since they are changed in place.
    def snapshot
        return [@name, @description, @rules.team_preview, @rules.ruleset.minLength, @rules.ruleset.maxLength,
                @rules.battle_mode, @rules.rules_hash[:level_adjust], @rules.rules_hash[:pokemon].dup, @rules.rules_hash[:team].dup]
    end

    def dirty?
        return snapshot != @saved_snapshot
    end

    def mark_saved!
        @saved_snapshot = snapshot
    end
end

# pbMessage's menu widens to fit its longest entry.
def pbTruncateForMenu(text, max_length = 20)
    return text if text.length <= max_length
    return "#{text[0, max_length - 3]}..."
end

# Unreadable files are reported once, on entry; the console has the reasons. Rules
# this build lacks are warned of on opening their ruleset, since saving drops them.
def pbManageCustomRulesets
    command = 0
    unreadable = []
    unknown = {}
    local_rules = CableClub.load_local_rules(unreadable, unknown)
    if !unreadable.empty?
        pbMessage(_INTL("{1} ruleset file(s) couldn't be read and were skipped: {2}",
                        unreadable.length, unreadable.join(", ")))
    end
    loop do
        cmds = []
        cmdNew = cmds.length
        cmds.push(_INTL("New Ruleset"))
        cmdEdit = -1
        if !local_rules.empty?
            cmdEdit = cmds.length
            cmds.push(_INTL("Edit Existing"))
        end
        cmds.push(_INTL("Cancel"))
        command = pbMessage(_INTL("What do you want to do with custom rulesets?"), cmds, cmds.length, nil, command)
        if command == cmdNew
            pbEditRuleset(RulesetBuilder.new)
        elsif cmdEdit >= 0 && command == cmdEdit
            entry = pbPickExistingRuleset(local_rules)
            if entry
                if unknown[entry[3]]
                    pbMessage(_INTL("This game doesn't have some of this ruleset's rules, so saving will remove them: {1}",
                                    unknown[entry[3]].join(", ")))
                end
                pbEditRuleset(RulesetBuilder.new(*entry))
            end
        else
            break
        end
        unknown.clear
        local_rules = CableClub.load_local_rules([], unknown)
    end
end

def pbPickExistingRuleset(local_rules)
    cmds = local_rules.map { |entry| entry[0] }
    idx = pbMessage(_INTL("Edit which ruleset?"), cmds, -1)
    return nil if idx < 0
    return local_rules[idx]
end

# Returns [name, desc, rules, filename] if saved at least once, else nil.
def pbEditRuleset(builder)
    saved_once = false
    command = 0
    loop do
        cmds = [
            _INTL("Name: {1}", builder.name.empty? ? _INTL("(none)") : builder.name),
            _INTL("Description: {1}", builder.description.empty? ? _INTL("(none)") : pbTruncateForMenu(builder.description)),
            _INTL("Party Size: {1}", pbDescribePartySize(builder.rules)),
            _INTL("Team Preview: {1}", pbDescribeTeamPreview(builder.rules)),
            _INTL("Battle Mode: {1}", builder.rules.battle_mode || "single"),
            _INTL("Level Adjustment: {1}", pbDescribeLevelAdjustment(builder.rules)),
            _INTL("Pokémon Rules ({1})", builder.rules.rules_hash[:pokemon].length),
            _INTL("Team Rules ({1})", builder.rules.rules_hash[:team].length),
        ]
        cmdSave = cmds.length
        cmds.push(_INTL("Save"))
        # Until the first save, Save As is the same as Save.
        cmdSaveAs = -1
        if builder.filename
            cmdSaveAs = cmds.length
            cmds.push(_INTL("Save As"))
        end
        cmds.push(_INTL("Back"))
        msgName = builder.name.empty? ? _INTL("this ruleset") : builder.name
        command = pbMessage(_INTL("What rules do you want {1} to contain?", msgName), cmds, cmds.length, nil, command)
        case command
        when 0
            # pbEnterText only allows Escape with minlength 0. Empty keeps the
            # old value.
            typed = pbEnterText(_INTL("Ruleset name"), 0, 36, builder.name)
            builder.name = typed unless typed.empty?
        when 1
            typed = pbEnterText(_INTL("Ruleset description"), 0, 64, builder.description)
            builder.description = typed unless typed.empty?
        when 2 then pbEditPartySize(builder.rules)
        when 3 then pbEditTeamPreview(builder.rules)
        when 4 then pbEditBattleMode(builder.rules)
        when 5 then pbEditLevelAdjustment(builder.rules)
        when 6 then pbEditClauseList(builder.rules, :pokemon, :addPokemonRule, PokemonRuleMetadata.classes, _INTL("Pokémon Rules"))
        when 7 then pbEditClauseList(builder.rules, :team, :addTeamRule, TeamRuleMetadata.classes, _INTL("Team Rules"))
        else
            if command == cmdSave
                saved_once = true if pbSaveRuleset(builder, false)
            elsif cmdSaveAs >= 0 && command == cmdSaveAs
                saved_once = true if pbSaveRuleset(builder, true)
            elsif !builder.dirty? || pbConfirmMessage(_INTL("Discard unsaved changes?"))
                break
            end
        end
    end
    return nil if !saved_once
    return [builder.name, builder.description, builder.rules, builder.filename]
end

def pbDescribePartySize(rules)
    return _INTL("{1}-{2}", rules.ruleset.minLength, rules.ruleset.maxLength)
end

def pbDescribeTeamPreview(rules)
    return rules.team_preview > 0 ? _INTL("{1}s", rules.team_preview) : _INTL("Off")
end

def pbDescribeLevelAdjustment(rules)
    adjustment = rules.levelAdjustment
    return adjustment ? adjustment.class.builder_name : _INTL("None")
end

# Cancelling either prompt leaves both sizes as they were.
def pbEditPartySize(rules)
    minValue = pbPromptNumber(_INTL("Minimum party size"), 1, Settings::MAX_PARTY_SIZE, rules.ruleset.minLength)
    return if !minValue
    maxValue = pbPromptNumber(_INTL("Maximum party size"), minValue, Settings::MAX_PARTY_SIZE, rules.ruleset.maxLength)
    return if !maxValue
    rules.setNumberRange(minValue, maxValue)
end

def pbEditTeamPreview(rules)
    seconds = pbPromptNumber(_INTL("Team preview duration in seconds (0 to disable)"), 0, 999, rules.team_preview)
    rules.setTeamPreview(seconds) if seconds
end

def pbEditBattleMode(rules)
    cmds = [_INTL("Single"), _INTL("Double"), _INTL("Triple")]
    modes = ["single", "double", "triple"]
    cmd = pbMessage(_INTL("Battle Mode"), cmds, -1)
    rules.setBattleMode(modes[cmd]) if cmd >= 0
end

def pbEditLevelAdjustment(rules)
    cmds = [_INTL("None")]
    classes = [nil]
    LevelAdjustmentMetadata.classes.each do |klass|
        cmds.push(klass.builder_name)
        classes.push(klass)
    end
    cmds.push(_INTL("Back"))
    command = 0
    loop do
        command = pbMessage(_INTL("Level Adjustment"), cmds, cmds.length, nil, command)
        return if command == cmds.length - 1
        klass = classes[command]
        if klass.nil?
            rules.setLevelAdjustment(nil)
            return
        end
        detail_cmd = pbMessage(klass.builder_desc, [_INTL("Use This"), _INTL("Back")], 2)
        next if detail_cmd != 0
        args = pbPromptClauseArgs(klass)
        next if !args
        rules.setLevelAdjustment(klass, *args)
        return
    end
end

# For both Pokémon Rules and Team Rules.
def pbEditClauseList(rules, hash_key, add_method, classes, title)
    command = 0
    loop do
        current = rules.rules_hash[hash_key]
        cmds = current.map { |entry| pbDescribeClauseEntry(entry) }
        cmds.push(_INTL("Add Clause"))
        cmds.push(_INTL("Back"))
        command = pbMessage(title, cmds, cmds.length, nil, command)
        break if command == cmds.length - 1
        if command == current.length
            pbAddClause(rules, add_method, classes)
        else
            pbEditExistingClauseEntry(rules, hash_key, command, cmds[command])
        end
    end
end

def pbDescribeClauseEntry(entry)
    klass, *tagged_args = entry
    values = CableClub.untag_rule_args(tagged_args)
    full = values.empty? ? klass.builder_name : "#{klass.builder_name} (#{values.join(', ')})"
    return pbTruncateForMenu(full)
end

def pbAddClause(rules, add_method, classes)
    cmds = classes.map(&:builder_name)
    cmds.push(_INTL("Back"))
    command = 0
    loop do
        command = pbMessage(_INTL("Add which clause?"), cmds, cmds.length, nil, command)
        break if command == cmds.length - 1
        klass = classes[command]
        detail_cmd = pbMessage(klass.builder_desc, [_INTL("Add This"), _INTL("Back")], 2)
        next if detail_cmd != 0
        args = pbPromptClauseArgs(klass)
        next if !args
        rules.send(add_method, klass, *args)
        break
    end
end

def pbEditExistingClauseEntry(rules, hash_key, index, description)
    cmd = pbMessage(description, [_INTL("Remove"), _INTL("Back")], 2)
    return if cmd != 0
    rules.rules_hash[hash_key].delete_at(index)
    pbRebuildRuleset(rules)
end

# PokemonRuleSet can't remove a rule, so after a removal from rules_hash the
# ruleset is rebuilt from it.
def pbRebuildRuleset(rules)
    pokemon_recipe = rules.rules_hash[:pokemon].dup
    team_recipe = rules.rules_hash[:team].dup
    rules.ruleset.clearPokemonRules
    rules.ruleset.clearTeamRules
    rules.rules_hash[:pokemon] = []
    rules.rules_hash[:team]    = []
    pokemon_recipe.each { |klass, *tagged_args| rules.addPokemonRule(klass, *CableClub.untag_rule_args(tagged_args)) }
    team_recipe.each { |klass, *tagged_args| rules.addTeamRule(klass, *CableClub.untag_rule_args(tagged_args)) }
end

# Prompts for each of klass.builder_args. Returns nil if one is cancelled.
def pbPromptClauseArgs(klass)
    args = []
    klass.builder_args.each do |arg_type, label|
        value = pbPromptClauseArg(arg_type, label)
        return nil if value.nil?
        value.is_a?(Array) ? args.concat(value) : args.push(value)
    end
    return args
end

def pbPromptClauseArg(arg_type, label)
    case arg_type
    when :int
        return pbPromptNumber(label, 0, 9999)
    when :level
        max_level = GameData::GrowthRate.max_level
        return pbPromptNumber(label, 1, max_level, max_level)
    when :tenths
        tenths = pbPromptNumber(label, 1, 999)
        return tenths && (tenths / 10.0)
    when :species_list
        return pbPickMultiple(label, GameData::Species) { pbChooseSpeciesList }
    when :item_list
        return pbPickMultiple(label, GameData::Item) { pbListScreen(label, ItemLister.new) }
    when :move_list
        return pbPickMultiple(label, GameData::Move) { pbChooseMoveList }
    end
end

# Returns nil if cancelled. The range can't include negatives, as -1 marks a cancel.
def pbPromptNumber(label, min, max, initial = min)
    params = ChooseNumberParams.new
    params.setRange(min, max)
    params.setInitialValue(initial)
    params.setCancelValue(-1)
    number = pbMessageChooseNumber(label, params)
    return number == -1 ? nil : number
end

# Collects IDs from the picker block, showing those picked so far. Cancelling
# the first pick returns nil; cancelling a later one keeps the picks. A repeat
# pick is ignored.
def pbPickMultiple(label, gamedata_class)
    picked = []
    loop do
        choice = yield
        break if choice.nil? && picked.empty?
        picked.push(choice) if choice && !picked.include?(choice)
        names = picked.map { |id| gamedata_class.get(id).name }.join(", ")
        prompt = _INTL("{1}\nSo far: {2}", label, names)
        next_cmd = pbMessage(prompt, [_INTL("Add Another"), _INTL("Done"), _INTL("Cancel Clause")], 3)
        return picked if next_cmd == 1
        return nil if next_cmd == 2
    end
    return nil
end

# Checks what CableClub.load_rule_file requires, so the file loads back.
def pbSaveRuleset(builder, save_as)
    if builder.name.strip.empty?
        pbMessage(_INTL("Give this ruleset a name first."))
        return false
    end
    if builder.description.strip.empty?
        pbMessage(_INTL("Give this ruleset a description first."))
        return false
    end
    if builder.rules.ruleset.maxLength <= 0
        pbMessage(_INTL("Set a party size first."))
        return false
    end
    filename = builder.filename
    if save_as || !filename
        suggested = pbRulesetFileStem(builder.name)
        typed = pbEnterText(_INTL("File name (without .rules)"), 0, 32, suggested)
        return false if typed.empty?
        filename = "#{pbRulesetFileStem(typed.sub(/\.rules\z/i, ''))}.rules"
        full_path = "#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/#{filename}"
        return false if File.exist?(full_path) && !pbConfirmMessage(_INTL("{1} already exists. Overwrite?", filename))
    elsif !pbConfirmMessage(_INTL("Overwrite {1}?", filename))
        return false
    end
    begin
        CableClub.write_rule_file(filename, [builder.name, builder.description, builder.rules])
    rescue CableClub::RuleFileError, SystemCallError, IOError => e
        pbMessage(_INTL("This ruleset can't be saved: {1}", e.message))
        return false
    end
    builder.filename = filename
    builder.mark_saved!
    pbMessage(_INTL("Ruleset saved."))
    return true
end

# Dropping dots and slashes keeps the file inside LocalPresets/.
def pbRulesetFileStem(text)
    stem = text.gsub(/[^A-Za-z0-9 _-]/, "").strip.gsub(/\s+/, "_")
    return stem.empty? ? "ruleset" : stem
end
