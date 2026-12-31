class PokemonRuleSet
    # Explains why hasValidTeam?(list) is false: every distinct problem with any
    # team of an allowed size that could be picked from the list.
    def registrationErrors(list)
        list ||= []
        return validityErrors(list) if list.length < minTeamLength
        errors = []
        # Not maxTeamLength, which is never below a full party: a team too big
        # to enter would only add that it's too big.
        (minTeamLength..maxLength).each do |size|
            pbEachCombination(list, size) { |team| errors.concat(validityErrors(team)) }
        end
        return errors.uniq
    end
end

class PokemonPartyScreen
    def pbPokemonMultipleEntryScreenOrder(ruleset)
        annot = []
        statuses = []
        ordinals = [
            _INTL("INELIGIBLE"),
            _INTL("NOT ENTERED"),
            _INTL("BANNED"),
            _INTL("FIRST"),
            _INTL("SECOND"),
            _INTL("THIRD"),
            _INTL("FOURTH"),
            _INTL("FIFTH"),
            _INTL("SIXTH")
        ]
        if !ruleset.hasValidTeam?(@party)
            # Not pbDisplay, as the scene hasn't started.
            pbMessage(_INTL("I'm sorry, you do not have a valid Pokémon team with these rules."))
            pbMessageIssues(ruleset.registrationErrors(@party))
            return nil
        end
        ret = nil
        addedEntry = false
        (0...@party.length).each do |i|
            statuses[i] = ruleset.isPokemonValid?(@party[i]) ? 1 : 2
        end
        (0...@party.length).each do |i|
            annot[i] = ordinals[statuses[i]]
        end
        @scene.pbStartScene(@party, _INTL("Choose Pokémon and confirm."), annot, true)
        loop do
            realorder = []
            (0...@party.length).each do |i|
                (0...@party.length).each do |j|
                    if statuses[j] == i + 3
                        realorder.push(j)
                        break
                    end
                end
            end
            (0...realorder.length).each do |i|
                statuses[realorder[i]] = i + 3
            end
            (0...@party.length).each do |i|
                annot[i] = ordinals[statuses[i]]
            end
            @scene.pbAnnotate(annot)
            if realorder.length == ruleset.number && addedEntry
                @scene.pbSelect(6)
            end
            @scene.pbSetHelpText(_INTL("Choose Pokémon and confirm."))
            pkmnid = @scene.pbChoosePokemon
            addedEntry = false
            if pkmnid == 6 # Confirm was chosen
                ret = []
                test_ret = []
                realorder.each do |i|
                    ret.push(i)
                    test_ret.push(@party[i])
                end
                break if ruleset.isValid?(test_ret)
                pbDisplay(_INTL("I'm sorry, this team isn't allowed."))
                pbMessageIssues(ruleset.validityErrors(test_ret))
                ret = nil
                test_ret = nil
            end
            break if pkmnid < 0 # Canceled
            cmdEntry   = -1
            cmdNoEntry = -1
            commands = []
            if (statuses[pkmnid] || 0) == 1
                commands[cmdEntry = commands.length] = _INTL("Entry")
            elsif (statuses[pkmnid] || 0) > 2
                commands[cmdNoEntry = commands.length] = _INTL("No Entry")
            end
            pkmn = @party[pkmnid]
            commands[cmdSummary = commands.length]   = _INTL("Summary")
            commands[commands.length]                = _INTL("Cancel")
            command = @scene.pbShowCommands(_INTL("Do what with {1}?", pkmn.name), commands) if pkmn
            if cmdEntry >= 0 && command == cmdEntry
                if realorder.length >= ruleset.number && ruleset.number > 0
                    pbDisplay(_INTL("No more than {1} Pokémon may enter.", ruleset.number))
                else
                    statuses[pkmnid] = realorder.length + 3
                    addedEntry = true
                    pbRefreshSingle(pkmnid)
                end
            elsif cmdNoEntry >= 0 && command == cmdNoEntry
                statuses[pkmnid] = 1
                pbRefreshSingle(pkmnid)
            elsif cmdSummary >= 0 && command == cmdSummary
                @scene.pbSummary(pkmnid)
            end
        end
        @scene.pbEndScene
        return ret
    end
end
