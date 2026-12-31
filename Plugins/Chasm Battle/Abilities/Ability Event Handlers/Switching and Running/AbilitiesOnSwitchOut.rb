BattleHandlers::AbilityOnSwitchOut.add(:REGENERATOR,
  proc { |_ability, battler, _battle, endOfBattle|
      next if endOfBattle
      battler.pbRecoverHP(battler.totalhp / 4.0, false, false, false)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:NATURALCURE,
  proc { |ability, battler, _battle, endOfBattle|
      next if endOfBattle
      next unless battler.pbHasAnyStatus?
      battler.pbCureStatus(false)
      battler.aiLearnsAbility(ability)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:FLYBY,
  proc { |ability, battler, battle, _endOfBattle|
      next if battle.pbAllFainted?(battler.idxOpposingSide)
      target = battler.pbDirectOpposing(true)
      battle.forceUseMove(battler, :GUST, target.index, ability: ability)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:REFUGE,
  proc { |_ability, battler, _battle, endOfBattle|
      next if endOfBattle
      battler.position.applyEffect(:Refuge, battler.pokemonIndex)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:POORCONDUCT,
  proc { |ability, battler, battle, endOfBattle|
      next if endOfBattle
      battle.pbShowAbilitySplash(battler, ability)
      battle.eachOtherSideBattler(battler.index) do |b|
          next unless b.near?(battler)
          b.pbLowerMultipleStatSteps([:ATTACK, 1, :SPECIAL_ATTACK, 1], battler, showFailMsg: true)
      end
      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:STORMTRAIL,
  proc { |_ability, battler, _battle, endOfBattle|
      next if endOfBattle
      battler.position.applyEffect(:StormTrail, battler.pokemonIndex)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:MISTTRAIL,
  proc { |_ability, battler, _battle, endOfBattle|
      next if endOfBattle
      battler.position.applyEffect(:MistTrail, battler.pokemonIndex)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:MAGMATRAIL,
  proc { |_ability, battler, _battle, endOfBattle|
      next if endOfBattle
      battler.position.applyEffect(:MagmaTrail, battler.pokemonIndex)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:INSECTCOLLECTOR,
  proc { |ability, battler, battle, _endOfBattle|
      next if battle.pbAllFainted?(battler.idxOpposingSide)
      target = battler.pbDirectOpposing(true)
      battle.forceUseMove(battler, :COVET, target.index, ability: ability)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:CLUMSYKINESIS,
  proc { |ability, battler, battle, endOfBattle|
      next if endOfBattle
      droppableItems = battler.loseableItems
      next if droppableItems.empty?
      battle.pbShowAbilitySplash(battler, ability)
      chosenItem = battle.pbChooseTriggeredOption(battler, droppableItems, droppableItems.map { |item| getItemName(item) },
                                                  _INTL("Which item should {1} drop?", battler.pbThis(true)), ai_default_index: 0)
      battler.removeItem(chosenItem)
      battle.pbDisplay(_INTL("{1} dropped its {2}!", battler.pbThis, getItemName(chosenItem)))
      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::AbilityOnSwitchOut.add(:COSTUMECHANGE,
  proc { |_ability, battler, battle, endOfBattle|
      next if endOfBattle
      next unless battler.species == :ORICORIO
      forms = [0, 1, 2, 3]
      formNames = forms.map { |form| GameData::Species.get_species_form(:ORICORIO, form).form_name }
      chosenForm = battle.pbChooseTriggeredOption(battler, forms, formNames,
                                                  _INTL("Which form should it take?"), ai_default_index: 0)
      battler.pbChangeForm(chosenForm, _INTL("{1} takes on a new style!", battler.pbThis))
  }
)
