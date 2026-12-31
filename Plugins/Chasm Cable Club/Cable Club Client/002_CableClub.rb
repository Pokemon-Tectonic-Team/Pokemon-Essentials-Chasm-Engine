module CableClub
    # The two clients disagree on what happens next. A BattleInterruptedError, so a
    # desync mid-battle reaches do_battle's recovery.
    class DesyncError < PokeBattle_Battle::BattleInterruptedError
        attr_accessor :log_path
        # True if the other client reported the desync, rather than this one.
        attr_accessor :remote
    end

    ACTIVITY_OPTIONS = { :battle => _INTL("battle"),
                        :trade => _INTL("trade"),
                        :record_mix => _INTL("mix records") }.freeze

    # Tells the other client about a desync so it stops waiting. Best effort, so a failure
    # can't hide the desync. Not sent back for one the other client reported.
    def self.notify_desync(connection, error)
        return if error.remote
        connection.send do |writer|
            writer.sym(:desync)
            writer.str(error.message)
        end
    rescue StandardError => e
        echoln("WARNING: Couldn't tell the other client about the desync (#{e.message})")
    end

    # Each client sends this once it has recovered from a desync, its own or the other's,
    # and then drops what the other sent until the other's arrives (read_resync). What came
    # before belongs to the exchange that desynced, such as the other's own :desync when
    # both clients detected it, which would otherwise be recovered from a second time.
    def self.send_resync(connection)
        connection.send { |writer| writer.sym(:resync) }
    end

    # Reads at most one of the other client's records, dropping it. True if it was its
    # :resync.
    def self.read_resync(connection)
        resynced = false
        connection.update do |record|
            resynced = record.sym == :resync
            record.str until record.empty?
        end
        return resynced
    rescue DesyncError
        return false
    end

    # Logs a desync outside battle, named like PokeBattle_CableClub#pbDumpDesyncLog's log
    # but with no RNG history. Returns its path, or nil if it couldn't be written.
    def self.write_desync_log(client_id, error)
        makeFolder("Analysis")
        timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
        filename = "Analysis/desync_log_client#{client_id}_#{timestamp}.txt"
        File.open(filename, "w:UTF-8") do |f|
            f.puts("=== Cable Club Desync Log ===")
            f.puts("Context: Non-battle (no RNG diagnostics)")
            f.puts("Client ID: #{client_id}")
            f.puts("Error: #{error.message}")
            f.puts("Logged: #{Time.now}")
            f.puts("Backtrace:")
            (error.backtrace || []).each { |line| f.puts("  #{line}") }
        end
        return filename
    rescue StandardError
        return nil
    end

    # The "please report this" messages every desync recovery shows after its own opening
    # line. log_path is nil if no log was saved.
    def self.show_desync_report(log_path)
        pbMessage(_INTL("Please visit the Discord through the main menu and report this issue to the developers."))
        if log_path
            msg = _INTL("A log of the issue has been saved to:")
            msg += "\n#{log_path}"
            pbMessage(msg)
            pbMessage(_INTL("Please ensure both players' logs are attached with your report."))
        else
            msg = _INTL("Unfortunately, a log of the error could not be saved.")
            msg += "\n#{_INTL('This will make diagnosing the issue difficult, so we may not be able to help.')}"
            pbMessage(msg)
        end
    end

    def self.pokemon_order(client_id)
        case client_id
        when 0 then [0, 1, 2, 3, 4, 5]
        when 1 then [1, 0, 3, 2, 5, 4]
        else; raise "Unknown client_id: #{client_id}"
        end
    end

    # The index the other client has for the battler at this one's index. -1 (no
    # battler) stays -1.
    def self.peer_index(index)
        return index if index < 0
        return index ^ 1
    end

    # True if the battle ended in a desync, which leaves the caller to resync.
    def self.do_battle(connection, client_id, battle_rules, player_party, partner, partner_party, previewed_opponent_party: nil, opponent_standby_party: nil)
        $Trainer.heal_party # Avoids having to transmit damaged state.
        partner_party.each(&:heal) # back to back battles desync without it.
        oldlevels = battle_rules.adjustLevels($Trainer.party, partner_party)
        olditems  = $Trainer.party.transform { |p| p.items.transform { |i| i } }
        olditems2 = partner_party.transform { |p| p.items.transform { |i| i }  }
        if !DISABLE_SKETCH_ONLINE
            oldmoves  = $player.party.transform { |p| p.moves.dup }
            oldmoves2 = partner_party.transform { |p| p.moves.dup }
        end
        scene = pbNewBattleScene
        battle = PokeBattle_CableClub.new(connection, client_id, scene, player_party, partner_party, partner,
            previewed_opponent_party: previewed_opponent_party, opponent_standby_party: opponent_standby_party)
        battle.endSpeechesWin = [partner.win_text]
        battle.endSpeeches = [partner.lose_text]
        battle.items = []
        battle.internalBattle = false
        battle_rules.applyBattleMode(battle)
        trainerbgm = pbGetTrainerBattleBGM(partner)
        Events.onStartBattle.trigger(nil, nil)
        # XXX: Configuring Online Battle Rules
        setBattleRule("environment", :None)
        setBattleRule("weather", :None)
        setBattleRule("terrain", :None)
        setBattleRule("backdrop", "indoor1")
        pbPrepareBattle(battle)
        battle.registerRules
        $PokemonTemp.clearBattleRules
        exc = nil
        desynced = false
        pbBattleAnimation(trainerbgm, battle.singleBattle? ? 1 : 3, [partner]) {
            pbSceneStandby {
                begin
                    battle.pbStartBattle
                rescue Connection::Disconnected
                    scene.pbEndBattle(0)
                    exc = $!
                rescue CableClub::DesyncError => e
                    # Ends like an aborted battle, keeping the session open for a rematch.
                    e.log_path = battle.pbDumpDesyncLog(e)
                    CableClub.notify_desync(connection, e)
                    # Explained before the battle fades out.
                    pbMessage(_INTL("I'm sorry, the connection with the other trainer became out of sync, so the battle has been ended early."))
                    CableClub.show_desync_report(e.log_path)
                    scene.pbEndBattle(0)
                    desynced = true
                ensure
                    $Trainer.party.each_with_index do |pkmn, i|
                        pkmn.heal
                        pkmn.makeUnmega
                        pkmn.makeUnprimal
                        pkmn.setItems(olditems[i])
                        pkmn.moves = oldmoves[i] if !DISABLE_SKETCH_ONLINE
                    end
                    partner_party.each_with_index do |pkmn, i|
                        pkmn.heal
                        pkmn.makeUnmega
                        pkmn.makeUnprimal
                        pkmn.setItems(olditems2[i])
                        pkmn.moves = oldmoves2[i] if !DISABLE_SKETCH_ONLINE
                    end
                    battle_rules.unadjustLevels($Trainer.party, partner_party, oldlevels)
                    # Set by PokeBattle_CableClub#initialize. It goes stale once $Trainer.party is
                    # replaced, e.g. by the Battle Frontier.
                    $Trainer.standby_party = nil
                end
            }
        }
        # Here, not in pbEndOfBattle, which a desync or a disconnection skips.
        save_recording(battle)
        raise exc if exc
        return desynced
    end

    # Saves the battle for the VS Recorder. A failure mustn't end the session, or hide
    # the disconnection that ended the battle.
    def self.save_recording(battle)
        battle.saveBattle("Last online battle")
    rescue StandardError => e
        echoln("WARNING: Couldn't save the online battle's recording (#{e.message})")
    end

    def self.do_trade(index, you, your_pkmn)
        my_pkmn = $Trainer.party[index]
        $Trainer.pokedex.register(your_pkmn)
        $Trainer.pokedex.set_owned(your_pkmn.species)
        pbFadeOutInWithMusic(99_999) {
            scene = PokemonTrade_Scene.new
            scene.pbStartScreen(my_pkmn, your_pkmn, $Trainer.name, you.name)
            scene.pbTrade
            scene.pbEndScreen
        }
        $Trainer.party[index] = your_pkmn
    end

    def self.choose_pokemon
        chosen = -1
        pbFadeOutIn(99_999) {
            scene = PokemonParty_Scene.new
            screen = PokemonPartyScreen.new(scene, $Trainer.party)
            screen.pbStartScene(_INTL("Choose a Pokémon."), false)
            chosen = screen.pbChoosePokemon
            screen.pbEndScene
        }
        return chosen
    end

    def self.choose_team(ruleset)
        team_order = nil
        pbFadeOutIn(99_999) {
            scene = PokemonParty_Scene.new
            screen = PokemonPartyScreen.new(scene, $Trainer.party)
            team_order = screen.pbPokemonMultipleEntryScreenOrder(ruleset)
        }
        return team_order
    end

    def self.check_pokemon(pkmn)
        pbFadeOutIn(99_999) {
            scene = PokemonSummary_Scene.new
            screen = PokemonSummaryScreen.new(scene, markings: false)
            screen.pbStartScreen([pkmn], 0)
        }
    end

    # The loaded plugins, which the server requires both players to share.
    def self.write_plugins(writer)
        plugins = PluginManager.plugins
        writer.int(plugins.length)
        plugins.each do |name|
            writer.str(name)
            writer.str(PluginManager.version(name).to_s)
        end
    end

    def self.write_party(writer)
        writer.int($Trainer.party_count)
        $Trainer.party.each do |pkmn|
            write_pkmn(writer, pkmn)
        end
    end

    CONTEST_STATS = %i[cool beauty cute smart tough sheen].freeze

    def self.write_pkmn(writer, pkmn)
        write_pkmn_record(writer, online_pkmn_record(pkmn))
    end

    # The part of Pokemon#to_record that Cable Club sends, under the same keys.
    # Values are read through the getters, so what is lazily derived (gender,
    # shininess, the ability) is sent as this client derives it, and names are
    # sent safe for the wire.
    def self.online_pkmn_record(pkmn)
        record = {
            :species          => pkmn.species,
            :level            => pkmn.level,
            :personalID       => pkmn.personalID,
            :owner            => { :id => pkmn.owner.id, :name => pkmn.owner.safe_name, :gender => pkmn.owner.gender },
            :exp              => pkmn.exp,
            :form             => pkmn.form,
            :items            => pkmn.items,
            :itemTypeChosen   => pkmn.itemTypeChosen,
            :moves            => pkmn.moves.map { |move| { :id => move.id } },
            :first_moves      => pkmn.first_moves,
            :gender           => pkmn.gender,
            :shiny            => pkmn.shiny?,
            :ability          => pkmn.ability_id,
            :ability_index    => pkmn.ability_index,
            :nature           => pkmn.nature_id,
            :nature_for_stats => pkmn.nature_for_stats_id,
            :ev               => pkmn.ev,
            :happiness        => pkmn.happiness,
            :name             => pkmn.safe_name,
            :poke_ball        => pkmn.poke_ball,
            :steps_to_hatch   => pkmn.steps_to_hatch,
            :obtain_method    => pkmn.obtain_method,
            :obtain_map       => pkmn.obtain_map,
            :obtain_text      => pkmn.obtain_text,
            :obtain_level     => pkmn.obtain_level,
            :hatched_map      => pkmn.hatched_map,
            :fused            => pkmn.fused && online_pkmn_record(pkmn.fused),
        }
        CONTEST_STATS.each { |stat| record[stat] = pkmn.public_send(stat) }
        return record
    end

    # Writes the fields in the order parse_pkmn_record reads them, which is also
    # the order the relay server reads them in.
    def self.write_pkmn_record(writer, record)
        writer.sym(record[:species])
        writer.int(record[:level])
        writer.int(record[:personalID])
        writer.int(record[:owner][:id])
        writer.str(record[:owner][:name])
        writer.int(record[:owner][:gender])
        writer.int(record[:exp])
        writer.int(record[:form])
        writer.nil_or(:sym, record[:items][0])
        writer.nil_or(:sym, record[:items][1])
        writer.sym(record[:itemTypeChosen])
        writer.int(record[:moves].length)
        record[:moves].each { |move| writer.sym(move[:id]) }
        writer.int(record[:first_moves].length)
        record[:first_moves].each { |move| writer.sym(move) }
        writer.int(record[:gender])
        writer.nil_or(:bool, record[:shiny])
        writer.nil_or(:sym, record[:ability])
        writer.nil_or(:int, record[:ability_index])
        writer.nil_or(:sym, record[:nature])
        writer.nil_or(:sym, record[:nature_for_stats])
        GameData::Stat.each_main { |s| writer.int(record[:ev][s.id]) }
        writer.int(record[:happiness])
        writer.str(record[:name])
        writer.sym(record[:poke_ball])
        writer.int(record[:steps_to_hatch])
        writer.int(record[:obtain_method])
        writer.int(record[:obtain_map])
        writer.nil_or(:str, record[:obtain_text])
        writer.int(record[:obtain_level])
        writer.int(record[:hatched_map])
        CONTEST_STATS.each { |stat| writer.int(record[stat]) }
        writer.bool(!record[:fused].nil?)
        write_pkmn_record(writer, record[:fused]) if record[:fused]
    end

    def self.parse_party(record)
        party = []
        record.int.times do
            party << parse_pkmn(record)
        end
        return party
    end

    def self.parse_pkmn(record)
        pkmn_record = parse_pkmn_record(record)
        pkmn = Pokemon.from_record(pkmn_record)
        finish_parsed_pkmn(pkmn, pkmn_record)
        return pkmn
    end

    # Reads the fields write_pkmn_record writes, into a record for Pokemon.from_record.
    def self.parse_pkmn_record(record)
        pkmn_record = {}
        pkmn_record[:species] = record.sym
        pkmn_record[:level] = record.int
        pkmn_record[:personalID] = record.int
        # The language isn't sent, so the owner takes this player's.
        pkmn_record[:owner] = { :id => record.int, :name => record.str, :gender => record.int, :language => local_language }
        pkmn_record[:exp] = record.int
        pkmn_record[:form] = record.int
        pkmn_record[:items] = [record.nil_or(:sym), record.nil_or(:sym)].compact
        pkmn_record[:itemTypeChosen] = record.sym
        pkmn_record[:moves] = Array.new(record.int) { { :id => record.sym } }
        pkmn_record[:first_moves] = Array.new(record.int) { record.sym }
        pkmn_record[:gender] = record.int
        pkmn_record[:shiny] = record.nil_or(:bool)
        # The ability sent is dropped: it follows from the index, which is what
        # was chosen, since the two have disagreed before.
        record.nil_or(:sym)
        pkmn_record[:ability_index] = record.nil_or(:int)
        pkmn_record[:nature] = record.nil_or(:sym)
        pkmn_record[:nature_for_stats] = record.nil_or(:sym)
        pkmn_record[:ev] = {}
        GameData::Stat.each_main { |s| pkmn_record[:ev][s.id] = record.int }
        pkmn_record[:happiness] = record.int
        pkmn_record[:name] = record.str
        pkmn_record[:poke_ball] = record.sym
        pkmn_record[:steps_to_hatch] = record.int
        pkmn_record[:obtain_method] = record.int
        pkmn_record[:obtain_map] = record.int
        pkmn_record[:obtain_text] = record.nil_or(:str)
        pkmn_record[:obtain_level] = record.int
        pkmn_record[:hatched_map] = record.int
        CONTEST_STATS.each { |stat| pkmn_record[stat] = record.int }
        pkmn_record[:fused] = record.bool ? parse_pkmn_record(record) : nil
        return pkmn_record
    end

    def self.local_language
        return $Trainer ? $Trainer.language : 2
    end

    # The wire carries style values but no stats, so the stats are worked out
    # here, and HP is full since Pokemon.from_record starts from a new Pokémon.
    def self.finish_parsed_pkmn(pkmn, pkmn_record)
        pkmn.calc_stats
        finish_parsed_pkmn(pkmn.fused, pkmn_record[:fused]) if pkmn.fused
    end

    def self.parse_battle_rules(record)
        rules = []
        record.int.times do
            rules << parse_battle_rule(record)
        end
        return rules
    end

    # The class called name in classes (a rule metadata module's list), or nil. Names come
    # from files and other machines, so never look them up with const_get: that would let
    # them build any class, such as File.
    def self.find_rule_class(classes, name)
        return classes.find { |klass| klass.name == name }
    end

    def self.parse_battle_rule(record)
        name = record.str
        desc = record.str
        rule = PokemonOnlineRules.new
        rule.setTeamPreview(record.int)
        rule.setNumberRange(record.int, record.int)
        # level adjustment
        level_adjustment = record.nil_or(:str)
        if level_adjustment
            level_adjustment_data = level_adjustment.split(";")
            level_adjustmentClass = find_rule_class(LevelAdjustmentMetadata.classes, level_adjustment_data.shift)
            level_adjustment_args = process_args_type_hint(*level_adjustment_data)
            rule.setLevelAdjustment(level_adjustmentClass, *level_adjustment_args) if level_adjustmentClass
        end
        # battle mode
        battle_mode = record.nil_or(:str)
        rule.setBattleMode(battle_mode) if battle_mode
        # pokemon rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = find_rule_class(PokemonRuleMetadata.classes, clause_data.shift)
            clause_args = process_args_type_hint(*clause_data)
            rule.addPokemonRule(clauseClass, *clause_args) if clauseClass
        end
        # team rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = find_rule_class(TeamRuleMetadata.classes, clause_data.shift)
            clause_args = process_args_type_hint(*clause_data)
            rule.addTeamRule(clauseClass, *clause_args) if clauseClass
        end
        return [name, desc, rule]
    end

    def self.write_battle_rule(writer, battle_rule)
        name, desc, rule = battle_rule
        writer.str(name)
        writer.str(desc)
        writer.int(rule.team_preview)
        writer.int(rule.ruleset.minLength)
        writer.int(rule.ruleset.maxLength)
        if rule.rules_hash[:level_adjust]
            writer.str(rule.rules_hash[:level_adjust].join(";"))
        else
            writer.nil_or(:str, nil)
        end
        writer.nil_or(:str, rule.rules_hash[:battle_mode])
        writer.int(rule.rules_hash[:pokemon].length)
        rule.rules_hash[:pokemon].each do |pr|
            writer.str(pr.join(";"))
        end
        writer.int(rule.rules_hash[:team].length)
        rule.rules_hash[:team].each do |tr|
            writer.str(tr.join(";"))
        end
    end

    def self.get_server_info
        ret = [HOST, PORT]
        if safeExists?("serverinfo.ini")
            File.foreach("serverinfo.ini") do |line|
                case line
                when /^\s*[Hh][Oo][Ss][Tt]\s*=\s*(.+)$/
                    ret[0] = ::Regexp.last_match(1)
                when /^\s*[Pp][Oo][Rr][Tt]\s*=\s*(\d{1,5})$/
                    port = ::Regexp.last_match(1).to_i
                    ret[1] = port if port > 0 && port <= 65_535
                end
            end
        end
        return ret
    end

    # only handles int, float, bool, sym, and str
    def self.apply_args_type_hint(*args)
        ret = []
        args.each do |arg|
            case arg
            when Integer then ret.push([:int, arg])
            when Float then ret.push([:float, arg])
            when TrueClass, FalseClass then ret.push([:bool, arg])
            when String then ret.push([:str, arg])
            when Symbol then ret.push([:sym, arg])
            end
        end
        return ret
    end

    # takes a long chain of args, every second element is the original argument
    def self.process_args_type_hint(*args)
        ret = []
        r = nil
        args.each do |arg|
            if r
                case r
                when :int then ret.push(arg.to_i)
                when :float then ret.push(arg.to_f)
                when :bool
                    if arg == "true"
                        ret.push(true)
                    elsif arg == "false"
                        ret.push(false)
                    else
                        raise "expected bool, got #{arg}"
                    end
                when :str then ret.push(arg)
                when :sym then ret.push(arg.to_sym)
                end
                r = nil
            else
                r = arg.to_sym
            end
        end
        return ret
    end

    # A .rules file that can't be read, or a value that can't be written.
    class RuleFileError < StandardError; end

    # Reads the \\ and \" escapes in a ruleset's name, description and quoted args. Any
    # other backslash is an error.
    def self.unescape_rule_text(text)
        return text.gsub(/\\(.?)/m) do
            escaped = ::Regexp.last_match(1)
            raise RuleFileError, "invalid escape \"\\#{escaped}\" in \"#{text}\"" if !["\\", "\""].include?(escaped)
            escaped
        end
    end

    # Inverse of unescape_rule_text; quote: escapes quotes too, for quoted args. Refuses a
    # line break, which would end a network record.
    def self.escape_rule_text(text, quote: false)
        raise RuleFileError, "line break in \"#{text}\"" if text.match?(/[\r\n]/)
        text = text.gsub("\\") { "\\\\" }
        text = text.gsub("\"") { "\\\"" } if quote
        return text
    end

    # Splits a clause at commas outside quotes: 'Foo,"a,b"' -> ["Foo", "\"a,b\""]. Inside
    # quotes a backslash protects the next character; infer_rule_arg reads the escapes.
    def self.split_rule_fields(str)
        parts = []
        current = String.new
        in_quotes = false
        escaped = false
        str.each_char do |c|
            if escaped
                escaped = false
            elsif c == "\\" && in_quotes
                escaped = true
            elsif c == '"'
                in_quotes = !in_quotes
            elsif c == "," && !in_quotes
                parts.push(current.strip)
                current = String.new
                next
            end
            current << c
        end
        raise RuleFileError, "unterminated quote in \"#{str}\"" if in_quotes
        parts.push(current.strip)
        return parts
    end

    # Digits become an Integer, or a Float with a decimal point, true/false a Boolean, "text"
    # a String and anything else a Symbol, such as a species ID.
    def self.infer_rule_arg(str)
        str = str.strip
        case str
        when /\A-?\d+\z/ then return str.to_i
        when /\A-?\d+\.\d+\z/ then return str.to_f
        when "true" then return true
        when "false" then return false
        when /\A"(.*)"\z/m then return unescape_rule_text(::Regexp.last_match(1))
        else; return str.to_sym
        end
    end

    # "FixedLevelAdjustment,70" -> ["FixedLevelAdjustment", [70]]
    def self.parse_rule_clause(str)
        class_name, *args = split_rule_fields(str.strip)
        raise RuleFileError, "invalid rule clause \"#{str}\"" if !class_name || !/\A\w+\z/.match(class_name)
        return [class_name, args.map { |a| infer_rule_arg(a) }]
    end

    # "min,max" -> [min, max]. The server's rule (0 <= min <= max, max >= 1), plus
    # max <= Settings::MAX_PARTY_SIZE.
    def self.parse_party_size(value)
        min_text, sep, max_text = value.partition(",").map(&:strip)
        if !sep.empty? && min_text.match?(/\A\d+\z/) && max_text.match?(/\A\d+\z/)
            min_value = min_text.to_i
            max_value = max_text.to_i
            return [min_value, max_value] if min_value <= max_value && max_value.between?(1, Settings::MAX_PARTY_SIZE)
        end
        raise RuleFileError, "invalid PartySize \"#{value}\", expected \"min,max\" with " \
                             "0 <= min <= max and 1 <= max <= #{Settings::MAX_PARTY_SIZE}"
    end

    # Reads a rule file into {key => [raw value per line]}, plus "Name" from its [Name]
    # header. Skips blank lines and # comments.
    def self.parse_rule_file(path)
        name = nil
        data = Hash.new { |hash, key| hash[key] = [] }
        File.foreach(path, mode: "r:BOM|UTF-8") do |line|
            line = line.strip
            next if line.empty? || line.start_with?("#")
            header = /\A\[(.+)\]\z/.match(line)
            if header
                raise RuleFileError, "multiple [Name] headers found" if name
                name = header[1]
                next
            end
            key, sep, value = line.partition("=")
            raise RuleFileError, "invalid line \"#{line}\"" if sep.empty?
            data[key.strip].push(value.strip)
        end
        raise RuleFileError, "missing [Name] header" if !name
        data["Name"] = [name]
        return data
    end

    # Adds each clause through add_method (:addPokemonRule or :addTeamRule), skipping
    # rule classes not in classes and adding their names to unknown.
    def self.add_rule_clauses(rules, add_method, classes, clauses, unknown = [])
        clauses.each do |clause|
            class_name, args = parse_rule_clause(clause)
            klass = find_rule_class(classes, class_name)
            if klass
                rules.send(add_method, klass, *args)
            else
                unknown.push(class_name)
            end
        end
    end

    # [name, desc, rules] from a rule file. Raises RuleFileError for bad content. Rule
    # classes this build lacks are skipped, and their names added to unknown.
    def self.load_rule_file(path, unknown = [])
        data = parse_rule_file(path)
        name = unescape_rule_text(data["Name"].first)
        desc = data["Description"].first
        raise RuleFileError, "missing Description" if !desc
        desc = unescape_rule_text(desc)
        raise RuleFileError, "missing PartySize" if data["PartySize"].empty?
        rules = PokemonOnlineRules.new
        rules.setTeamPreview((data["TeamPreview"].first || "0").to_i)
        rules.setNumberRange(*parse_party_size(data["PartySize"].first))
        if !data["LevelAdjustment"].empty?
            class_name, level_adjustment_args = parse_rule_clause(data["LevelAdjustment"].first)
            level_adjustmentClass = find_rule_class(LevelAdjustmentMetadata.classes, class_name)
            if level_adjustmentClass
                rules.setLevelAdjustment(level_adjustmentClass, *level_adjustment_args)
            else
                unknown.push(class_name)
            end
        end
        rules.setBattleMode(data["BattleMode"].first.downcase) if !data["BattleMode"].empty?
        add_rule_clauses(rules, :addPokemonRule, PokemonRuleMetadata.classes, data["PokemonRules"], unknown)
        add_rule_clauses(rules, :addTeamRule, TeamRuleMetadata.classes, data["TeamRules"], unknown)
        return [name, desc, rules]
    end

    # Each LocalPresets/*.rules file as [name, desc, rules, filename]; the ruleset builder
    # saves edits back to filename. A file that fails to load is skipped with a console
    # warning, and its filename added to errors. A file with rule classes this build lacks
    # loads without them, and unknown maps its filename to their names.
    def self.load_local_rules(errors = [], unknown = {})
        files = []
        begin
            Dir.chdir("#{FOLDER_FOR_BATTLE_PRESETS}/") { Dir.glob("*.rules") { |f| files.push(f) } }
        rescue StandardError
            return []
        end
        rules = []
        files.each do |f|
            skipped = []
            rules.push(load_rule_file("#{FOLDER_FOR_BATTLE_PRESETS}/#{f}", skipped) + [f])
            unknown[f] = skipped.uniq if !skipped.empty?
        rescue StandardError => e
            echoln(_INTL("WARNING: Skipping ruleset file {1}/{2} ({3})", FOLDER_FOR_BATTLE_PRESETS, f, e.message))
            errors.push(f)
        end
        return rules
    end

    # Inverse of infer_rule_arg. Only a String is quoted, since bare it would read back as
    # a Symbol.
    def self.format_rule_arg(value)
        case value
        when Integer, Float, TrueClass, FalseClass, Symbol then return value.to_s
        when String then return "\"#{escape_rule_text(value, quote: true)}\""
        else; raise RuleFileError, "unwritable rule argument #{value.inspect} (#{value.class})"
        end
    end

    # Inverse of parse_rule_clause.
    def self.format_rule_clause(klass, *args)
        return ([klass.to_s] + args.map { |a| format_rule_arg(a) }).join(",")
    end

    # Strips the [:type, value] tags apply_args_type_hint puts on rules_hash args.
    def self.untag_rule_args(tagged_args)
        return tagged_args.map { |_tag, value| value }
    end

    # Inverse of load_rule_file. Raises RuleFileError, leaving any existing file alone, if
    # a value can't be written.
    def self.write_rule_file_to_path(path, battle_rule)
        name, desc, rules = battle_rule
        lines = []
        lines.push("[#{escape_rule_text(name)}]")
        lines.push("Description = #{escape_rule_text(desc)}")
        lines.push("TeamPreview = #{rules.team_preview}") if rules.team_preview > 0
        lines.push("PartySize = #{rules.ruleset.minLength},#{rules.ruleset.maxLength}")
        if rules.rules_hash[:level_adjust]
            klass, *tagged_args = rules.rules_hash[:level_adjust]
            lines.push("LevelAdjustment = #{format_rule_clause(klass, *untag_rule_args(tagged_args))}")
        end
        lines.push("BattleMode = #{rules.battle_mode.capitalize}") if rules.battle_mode
        rules.rules_hash[:pokemon].each do |klass, *tagged_args|
            lines.push("PokemonRules = #{format_rule_clause(klass, *untag_rule_args(tagged_args))}")
        end
        rules.rules_hash[:team].each do |klass, *tagged_args|
            lines.push("TeamRules = #{format_rule_clause(klass, *untag_rule_args(tagged_args))}")
        end
        File.open(path, "w:UTF-8") { |f| f.puts(lines) }
        return path
    end

    # Writes to LocalPresets/filename, creating the folder. The caller sanitises filename
    # and confirms overwrites.
    def self.write_rule_file(filename, battle_rule)
        makeFolder(FOLDER_FOR_BATTLE_PRESETS)
        return write_rule_file_to_path("#{FOLDER_FOR_BATTLE_PRESETS}/#{filename}", battle_rule)
    end
end
