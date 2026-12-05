ItemHandlers::UseFromBag.add(:POKEXRAY, proc { |_item|
    if getViewableTeams.empty?
        pbMessage(_INTL("There's no one near by to use the Poké X-Ray on!"))
        next 0
    end
    next 2
})

ItemHandlers::UseFromBag.copy(:POKEXRAY, :POKEXRAY2)

POKE_XRAY_WIDTH = 8
POKE_XRAY_HEIGHT = 6

def getViewableTeams
    viewableTeams = []
    eachTrainerWithAutoFollowerInMap do |event, trainer, partyIndex|
        next if event.name.downcase.include?("noxray")
        xDif = (event.x - $game_player.x).abs
        yDif = (event.y - $game_player.y).abs
        next unless xDif <= POKE_XRAY_WIDTH && yDif <= POKE_XRAY_HEIGHT # Must be nearby
        next if pbGetSelfSwitch(event.id, "D") # Must not already be fled
        next if event.character_name == ""

        # Remove any existing trainers with the same ID, and replace them with a new lower party index
        # if appropriate
        lowestPartyIndex = partyIndex
        viewableTeams.each do |_existingEvent, existingtrainer, existingPartyIndex|
            next unless existingtrainer == trainer
            lowestPartyIndex = existingPartyIndex if existingPartyIndex < lowestPartyIndex
        end
        viewableTeams.reject! do |_existingEvent, existingtrainer, _existingPartyIndex|
            existingtrainer == trainer
        end
        viewableTeams.push([event, trainer, lowestPartyIndex])
    end
    return viewableTeams
end

ItemHandlers::UseInField.add(:POKEXRAY, proc { |_item|
    viewableTeams = getViewableTeams
    if viewableTeams.empty?
        pbMessage(_INTL("There's no one near by to use the Poké X-Ray on!"))
        next 0
    end
    if viewableTeams.length == 1
        chosenTeamInfo = viewableTeams[0]
    else
        commands = viewableTeams.map do |_event, trainer, _partyIndex|
            trainer.full_name
        end
        commands.push(_INTL("Cancel"))
        choice = pbMessage(_INTL("Point the Poké X-Ray at which trainer?"), commands, commands.length)
        next 0 if choice == commands.length - 1
        chosenTeamInfo = viewableTeams[choice]
    end

    chosenEvent = chosenTeamInfo[0]
    chosenTrainer = chosenTeamInfo[1]
    chosenPartyIndex = chosenTeamInfo[2]

    pbMessage(_INTL("You point the Poké X-Ray at {1}...", chosenTrainer.full_name))

    showPokeXRayForTrainer(chosenTrainer, chosenPartyIndex)

    dialogueOnUsingPokeXRay(chosenEvent, chosenTrainer)

    next 1
})

ItemHandlers::UseInField.copy(:POKEXRAY, :POKEXRAY2)

def showPokeXRayForTrainer(chosenTrainer, chosenPartyIndex = 0, revealStates: nil)
    # Illusion-fooling swaps the real Pokémon objects in the showcase scene, which would leak
    # which slot actually has Illusion in partial-info mode (the swap itself reveals info
    # revealState doesn't know to hide) - so it's only safe to apply in full-info mode.
    #
    # Status/fainted badges are live battle state, not team info - only relevant for the
    # online note-taking mode. Against in-game trainers the X-Ray is meant to be a
    # comprehensive look at their whole team as brought into the fight, not a live tracker.
    flags = revealStates ? ["showstatuses"] : []
    trainerShowcase(chosenTrainer, npcTrainer: true, illusionsFool: revealStates.nil?, startWithIndex: chosenPartyIndex, revealStates: revealStates, flags: flags)
end

def dialogueOnUsingPokeXRay(_event, trainer)
    if trainer.trainer_type == :LEADER_Victoire
        pbMessage(_INTL("Victoire notices you glancing at the Poké X-Ray."))
        pbMessage(_INTL("She smiles slightly and gives you an inscrutable look."))
    end
end
