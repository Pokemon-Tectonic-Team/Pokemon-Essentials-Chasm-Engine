class PokemonDocumentationMenu_Scene
    def pbStartScene
        @viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
        @viewport.z = 99_999
        @sprites = {}
        @sprites["cmdwindow"] = Window_CommandPokemon.new([])
        @sprites["cmdwindow"].visible = false
        @sprites["cmdwindow"].viewport = @viewport
        @infostate = false
        @helpstate = false
        pbSEPlay("GUI menu open")
    end

    def pbShowCommands(commands)
        ret = -1
        cmdwindow = @sprites["cmdwindow"]
        cmdwindow.commands = commands
        cmdwindow.index    = $PokemonTemp.menuLastChoice
        cmdwindow.resizeToFit(commands)
        cmdwindow.x        = Graphics.width - cmdwindow.width
        cmdwindow.y        = 0
        cmdwindow.visible  = true
        loop do
            cmdwindow.update
            Graphics.update
            Input.update
            pbUpdateSceneMap
            if Input.trigger?(Input::BACK)
                ret = -1
                break
            elsif Input.trigger?(Input::USE)
                ret = cmdwindow.index
                $PokemonTemp.menuLastChoice = ret
                break
            end
        end
        return ret
    end

    def pbEndScene
        pbDisposeSpriteHash(@sprites)
        @viewport.dispose
    end

    def pbRefresh; end
end

class PokemonDocumentationMenu < PokemonPauseMenu
    def initialize(scene, battle = nil)
        super(scene)
        @battle = battle
    end

    def pbStartPokemonMenu
        if !$Trainer
            if $DEBUG
                pbMessage(_INTL("The player trainer was not defined, so the pause menu can't be displayed."))
                pbMessage(_INTL("Please see the documentation to learn how to set up the trainer player."))
            end
            return
        end
        @scene.pbStartScene
        endscene = true
        cmdTribesMenu = -1
        cmdPokeXRay = -1
        infoCommands = []
        if @battle
            regularXRayActive = (pbHasItem?(:POKEXRAY) || pbHasItem?(:POKEXRAY2)) && @battle.trainerBattle?
            upgradedXRayActive = pbHasItem?(:POKEXRAY2) && @battle.bossBattle?
            if regularXRayActive || upgradedXRayActive
                infoCommands[cmdPokeXRay = infoCommands.length] = getItemName(:POKEXRAY)
            end
        end
        infoCommands[cmdMasterDex = infoCommands.length] = _INTL("MasterDex")
        infoCommands[cmdMoveDex = infoCommands.length] = _INTL("MoveDex")
        infoCommands[cmdBattleGuide = infoCommands.length] = _INTL("Battle Guide")
        if @battle
            infoCommands[cmdTribesMenu = infoCommands.length] = _INTL("Tribes")
        end
        infoCommands.push(_INTL("Cancel"))
        loop do
            infoCommand = @scene.pbShowCommands(infoCommands)
            if infoCommand == cmdMasterDex
                pbFadeOutIn {
                    dexScene = PokemonPokedex_Scene.new
                    screen = PokemonPokedexScreen.new(dexScene)
                    screen.pbStartScreen
                }
            elsif infoCommand == cmdMoveDex
                openMoveDex
            elsif infoCommand == cmdBattleGuide
                showBattleGuide
            elsif cmdTribesMenu > -1 && infoCommand == cmdTribesMenu
                pbFadeOutIn {
                    tribalBonusScene = TribalBonusScene.new
                    screen = TribalBonusScreen.new(tribalBonusScene)
                    screen.pbStartScreen
                }
            elsif cmdPokeXRay > -1 && infoCommand == cmdPokeXRay
                if pbHasItem?(:POKEXRAY2) && @battle.bossBattle?
                    possibleAvatars = []
                    @battle.eachOtherSideBattler do |b|
                        next unless b.boss?
                        possibleAvatars.push(b)
                    end
                    if possibleAvatars.length == 1
                        bossViewer(possibleAvatars[0])
                    else
                        avatarCommands = possibleAvatars.map do |b|
                            _INTL("Avatar of {1}", b.name)
                        end
                        avatarCommands.push(_INTL("Cancel"))
                        choice = pbMessage(_INTL("Point the Poké X-Ray at which avatar?"), avatarCommands, avatarCommands.length)
                        next if choice == avatarCommands.length - 1
                        chosenAvatar = possibleAvatars[choice]
                        bossViewer(chosenAvatar)
                    end
                else
                    chosenTrainer = nil
                    if @battle.opponent.length == 1
                        chosenTrainer = @battle.opponent[0]
                    elsif @battle.trainerBattle?
                        opponentCommands = @battle.opponent.map(&:full_name)
                        opponentCommands.push(_INTL("Cancel"))
                        choice = pbMessage(_INTL("Point the Poké X-Ray at which trainer?"), opponentCommands, opponentCommands.length)
                        next if choice == opponentCommands.length - 1
                        chosenTrainer = @battle.opponent[choice]
                    end
                    if chosenTrainer
                        revealStates = @battle.is_online? ? PokeXRayRevealState.compute_all(chosenTrainer, @battle) : nil
                        showPokeXRayForTrainer(chosenTrainer, revealStates: revealStates)
                    end
                end
            else
                pbPlayCloseMenuSE
                break
            end
        end
        @scene.pbEndScene if endscene
    end
end

def showDocumentationMenu(battle = nil)
    docsMenuScene = PokemonDocumentationMenu_Scene.new
    docsMenuScreen = PokemonDocumentationMenu.new(docsMenuScene, battle)
    docsMenuScreen.pbStartPokemonMenu
end
