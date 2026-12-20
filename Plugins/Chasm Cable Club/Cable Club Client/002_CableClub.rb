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
    def self.do_battle(connection, client_id, battle_rules, player_party, partner, partner_party, opponent_standby_party: nil)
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
        battle = PokeBattle_CableClub.new(connection, client_id, scene, player_party, partner_party, partner, opponent_standby_party: opponent_standby_party)
        battle.endSpeechesWin = [partner.win_text]
        battle.endSpeeches = [partner.lose_text]
        battle.items = []
        battle.internalBattle = false
        battle_rules.applyBattleRules(battle)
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
            level_adjustmentClass = level_adjustment_data.shift
            level_adjustment_args = process_args_type_hint(*level_adjustment_data)
            if Object.const_defined?(level_adjustmentClass)
                rule.setLevelAdjustment(Kernel.const_get(level_adjustmentClass), *level_adjustment_args)
            end
        end
        # battle rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = clause_data.shift
            clause_args = process_args_type_hint(*clause_data)
            if Object.const_defined?(clauseClass)
                rule.addBattleRule(Kernel.const_get(clauseClass), *clause_args)
            end
        end
        # pokemon rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = clause_data.shift
            clause_args = process_args_type_hint(*clause_data)
            if Object.const_defined?(clauseClass)
                rule.addPokemonRule(Kernel.const_get(clauseClass), *clause_args)
            end
        end
        # subset rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = clause_data.shift
            clause_args = process_args_type_hint(*clause_data)
            if Object.const_defined?(clauseClass)
                rule.addSubsetRule(Kernel.const_get(clauseClass), *clause_args)
            end
        end
        # team rules
        record.int.times do
            clause_data = record.str.split(";")
            clauseClass = clause_data.shift
            clause_args = process_args_type_hint(*clause_data)
            if Object.const_defined?(clauseClass)
                rule.addTeamRule(Kernel.const_get(clauseClass), *clause_args)
            end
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
        writer.int(rule.rules_hash[:battle].length)
        rule.rules_hash[:battle].each do |br|
            writer.str(br.join(";"))
        end
        writer.int(rule.rules_hash[:pokemon].length)
        rule.rules_hash[:pokemon].each do |pr|
            writer.str(pr.join(";"))
        end
        writer.int(rule.rules_hash[:subset].length)
        rule.rules_hash[:subset].each do |sr|
            writer.str(sr.join(";"))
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

    # only handles int, bool, sym, and str
    def self.apply_args_type_hint(*args)
        ret = []
        args.each do |arg|
            case arg
            when Integer then ret.push([:int, arg])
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
end
