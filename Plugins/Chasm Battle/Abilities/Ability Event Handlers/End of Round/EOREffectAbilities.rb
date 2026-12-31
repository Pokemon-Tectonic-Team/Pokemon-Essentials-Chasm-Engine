BAD_DREAMS_DAMAGE_FRACTION = 0.125

BattleHandlers::EOREffectAbility.add(:BADDREAMS,
  proc { |ability, battler, battle|
      battle.eachOtherSideBattler(battler.index) do |b|
          next if !b.near?(battler) || !b.asleep?
          battle.pbShowAbilitySplash(battler, ability)
          next unless b.takesIndirectDamage?(true)
          battle.pbDisplay(_INTL("{1} is pained by its dreams!", b.pbThis))
          b.applyFractionalDamage(BAD_DREAMS_DAMAGE_FRACTION, false)
          battle.pbHideAbilitySplash(battler)
      end
  }
)

BattleHandlers::EOREffectAbility.add(:SPEEDBOOST,
  proc { |ability, battler, _battle|
      # A Pokémon's turnCount is 0 if it became active after the beginning of a
      # round
      battler.tryRaiseStat(:SPEED, battler, ability: ability, increment: 2) if battler.turnCount > 0
  }
)

BattleHandlers::EOREffectAbility.add(:SPINTENSITY,
  proc { |ability, battler, _battle|
      # A Pokémon's turnCount is 0 if it became active after the beginning of a
      # round
      battler.tryRaiseStat(:SPEED, battler, ability: ability) if battler.turnCount > 0
  }
)

BattleHandlers::EOREffectAbility.add(:STEEPMOMENTUM,
  proc { |ability, battler, _battle|
      unless battler.effects[:SteepMomentumDealtDamage]
          battler.pbRaiseMultipleStatSteps([:ATTACK, 2, :SPEED, 2], battler, ability: ability)
      end
      battler.effects[:SteepMomentumDealtDamage] = false
  }
)

BattleHandlers::EOREffectAbility.add(:HUNGERSWITCH,
  proc { |ability, battler, battle|
      if battler.species == :MORPEKO
          battle.pbShowAbilitySplash(battler, ability)
          battler.form = (battler.form == 0) ? 1 : 0
          battler.pbUpdate(true)
          battle.scene.pbChangePokemon(battler, battler.pokemon)
          battle.pbDisplay(_INTL("{1} transformed!", battler.pbThis))
          battler.refreshDataBox
          battle.pbHideAbilitySplash(battler)
      end
  }
)

BattleHandlers::EOREffectAbility.add(:IGNITIONCYCLE,
  proc { |ability, battler, battle|
      battle.pbShowAbilitySplash(battler, ability)
      if battler.statStepAtMax?(:SPEED)
          battle.pbDisplay(_INTL("{1} finally cooled off!", battler.pbThis))
          battler.steps[:SPEED] = 0
          battler.pbRecoverHP(battler.totalhp - battler.hp)
      elsif battler.tryRaiseStat(:SPEED, battler, increment: 3)
          battler.applyFractionalDamage(1.0 / 8.0, false)
          battle.pbDisplay(_INTL("{1}'s inner fire flared up!", battler.pbThis))
      end

      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::EOREffectAbility.add(:EXTREMEPOWER,
  proc { |ability, battler, battle|
      battle.pbShowAbilitySplash(battler, ability)
      battler.applyFractionalDamage(EOR_SELF_HARM_ABILITY_DAMAGE_FRACTION)
      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::EOREffectAbility.copy(:EXTREMEPOWER, :EXTREMEVOLTAGE, :LIVEFAST, :BURDENED, :FADINGFURY)

BattleHandlers::EOREffectAbility.add(:TENDERIZE,
  proc { |ability, battler, battle|
      battler.eachOther do |b|
          next unless b.numbed?
          b.pbLowerMultipleStatSteps(DEFENDING_STATS_2, battler, ability: ability)
          battle.pbHideAbilitySplash(battler)
      end
  }
)

BattleHandlers::EOREffectAbility.add(:SINKINGFEELING,
  proc { |ability, battler, battle|
      battler.eachOther do |b|
          next unless b.waterlogged?
          b.pbLowerMultipleStatSteps(ATTACKING_STATS_2, battler, ability: ability)
          battle.pbHideAbilitySplash(battler)
      end
  }
)

BattleHandlers::EOREffectAbility.add(:FLOURISHING,
  proc { |ability, battler, battle|
      # A Pokémon's turnCount is 0 if it became active after the beginning of a
      # round
      next if battler.turnCount == 0
      next unless %i[PUMPKABOO GOURGEIST].include?(battler.species)
      next if battler.form == 3
      battle.pbShowAbilitySplash(battler, ability)
      formChangeMessage = _INTL("{1} grows one size bigger!", battler.pbThis)
      battler.pbChangeForm(battler.form + 1, formChangeMessage)
      battle.pbDisplay(_INTL("{1} is fully grown!", battler.pbThis)) if battler.form == 3
      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::EOREffectAbility.add(:PRIMEVALFLOURISHING,
  proc { |ability, battler, battle|
      # A Pokémon's turnCount is 0 if it became active after the beginning of a
      # round
      next if battler.turnCount == 0
      next unless %i[PUMPKABOO GOURGEIST].include?(battler.species)
      next if battler.form == 3
      battle.pbShowAbilitySplash(battler, ability)
      formChangeMessage = _INTL("{1} grows one size bigger!", battler.pbThis)
      battler.pbChangeForm(battler.form + 1, formChangeMessage)
      battler.pbRaiseMultipleStatSteps(ALL_STATS_1, battler, ability: ability)
      battle.pbDisplay(_INTL("{1} is fully grown!", battler.pbThis)) if battler.form == 3
      battle.pbHideAbilitySplash(battler)
  }
)

PERSONAL_DEMESNE_DAMAGE_FRACTION = 1.0 / 10.0

BattleHandlers::EOREffectAbility.add(:PERSONALDEMESNE,
  proc { |ability, battler, battle|
      next unless battle.roomActive?
      anyPresent = false
      battler.eachOpposing do
          anyPresent = true
          break
      end
      next unless anyPresent
      battler.showMyAbilitySplash(ability)
      battler.eachOpposing do |b|
          if b.takesIndirectDamage?(true)
              battle.pbDisplay(_INTL("{1} is hurt by the foreboding presence!", b.pbThis))
              b.applyFractionalDamage(PERSONAL_DEMESNE_DAMAGE_FRACTION, false)
          end
      end
      battler.hideMyAbilitySplash
  }
)

BattleHandlers::EOREffectAbility.add(:FIREFESTIVAL,
  proc { |ability, battler, battle|
      battler.showMyAbilitySplash(ability)
      battle.eachBattler do |b|
          if b.takesIndirectDamage?(true)
              battle.pbDisplay(_INTL("{1} is splashed with fire!", b.pbThis))
              damageFraction = battle.getTypedHazardHPRatio(:FIRE, b)
              b.applyFractionalDamage(damageFraction, false)
          end
      end
      battler.hideMyAbilitySplash
  }
)

BattleHandlers::EOREffectAbility.add(:AUTOSTRUCTURE,
  proc { |ability, battler, battle|
      battler.showMyAbilitySplash(ability)

      # Store the current stats
      currentStats = {
        :ATTACK => battler.base_attack,
        :DEFENSE => battler.base_defense,
        :SPECIAL_ATTACK => battler.base_special_attack,
        :SPECIAL_DEFENSE => battler.base_special_defense,
        :SPEED => battler.base_speed,
      }
      # Change the stats
      battler.applyEffect(:BaseAttack, currentStats[:SPEED])
      battler.applyEffect(:BaseDefense, currentStats[:ATTACK])
      battler.applyEffect(:BaseSpecialAttack, currentStats[:DEFENSE])
      battler.applyEffect(:BaseSpecialDefense, currentStats[:SPECIAL_ATTACK])
      battler.applyEffect(:BaseSpeed, currentStats[:SPECIAL_DEFENSE])

      battle.pbDisplay(_INTL("{1} has restructured!", battler.pbThis))
      battler.hideMyAbilitySplash
  }
)

BattleHandlers::EOREffectAbility.add(:DISTORTEDGRAVITY,
  proc { |ability, battler, battle|
      next unless battle.gravityIntensified?
      battler.showMyAbilitySplash(ability)
      battle.eachOtherSideBattler(battler) do |b|
          if b.takesIndirectDamage?(true)
              battle.pbDisplay(_INTL("{1} is crushed by the distorted gravity!", b.pbThis))
              damageFraction = 1.0 / 16.0
              b.applyFractionalDamage(damageFraction, false)
          end
      end
      battler.hideMyAbilitySplash
  }
)

BattleHandlers::EOREffectAbility.add(:OSCILLATION,
  proc { |ability, battler, battle|
      next unless battler.hasAlteredStatSteps?
      battler.showMyAbilitySplash(ability)
      battler.invertStatSteps(false)
      battle.pbDisplay(_INTL("{1} turns upside down! Its stat steps are inverted!", battler.pbThis))
      battler.hideMyAbilitySplash
  }
)

BattleHandlers::EOREffectAbility.add(:PILEON,
  proc { |ability, battler, battle|
      if battler.turnCount != 0 && battler.turnCount % 3 == 0
          battler.showMyAbilitySplash(ability)
          if battler.effectAtMax?(:Stockpile)
              battle.pbDisplay(_INTL("{1} would have gathered power, but it can't stockpile any more!", battler.pbThis))
          else
              battle.pbDisplay(_INTL("{1} gathered up more power!", battler.pbThis))
              battler.incrementEffect(:Stockpile)
          end
          battler.hideMyAbilitySplash
      end
  }
)

BattleHandlers::EOREffectAbility.add(:INSCRUTABLEORDERS,
  proc { |ability, battler, battle|
      next if battler.effectActive?(:Torment)
      battle.pbShowAbilitySplash(battler, ability)
      battler.applyEffect(:Torment)
      battle.pbHideAbilitySplash(battler)
  }
)

BattleHandlers::EOREffectAbility.add(:AFTERSHOCK,
  proc { |ability, battler, battle|
      next unless battler.effects[:AftershockMoveId]
      move_id = battler.effects[:AftershockMoveId]
      preTarget = battler.effects[:AftershockTarget]
      # Remove the stored move before executing it.
      battler.disableEffect(:AftershockMoveId)
      battler.disableEffect(:AftershockTarget)
      battle.forceUseMove(battler, move_id, preTarget, moveUsageEffect: :AftershockUsedFlag, ability: ability)
  }
)

############################################
# Ability Code for cut or unused abilities
############################################

BattleHandlers::EOREffectAbility.add(:MOODY,
  proc { |ability, battler, battle|
      randomUp = []
      randomDown = []
      GameData::Stat.each_main_battle do |s|
          randomUp.push(s.id) if battler.pbCanRaiseStatStep?(s.id, battler)
          randomDown.push(s.id) if battler.pbCanLowerStatStep?(s.id, battler)
      end
      next if randomUp.empty? && randomDown.empty?
      battle.pbShowAbilitySplash(battler, ability)
      if !randomUp.empty?
          r = battle.pbRandom(randomUp.length)
          randomUpStat = randomUp[r]
          battler.tryRaiseStat(randomUpStat, battler, increment: 3)
          randomDown.delete(randomUp[r])
      end
      if !randomDown.empty?
          r = battle.pbRandom(randomDown.length)
          randomDownStat = randomDown[r]
          battler.tryLowerStat(randomDownStat, battler)
      end
      battle.pbHideAbilitySplash(battler)
      battler.pbItemStatRestoreCheck if !randomDown.empty?
  }
)

BattleHandlers::EOREffectAbility.add(:PERSISTENTGROWTH,
  proc { |ability, battler, battle|
      next unless battler.turnCount > 0
      battle.pbShowAbilitySplash(battler, ability)
      battler.pbRaiseMultipleStatSteps([:ATTACK, 1, :DEFENSE, 1, :SPECIAL_ATTACK, 1, :SPECIAL_DEFENSE, 1], battler)
      battler.tryLowerStat(:SPEED, battler)
      battle.pbHideAbilitySplash(battler)
  }
)

NOXIOUS_DAMAGE_FRACTION = 1.0 / 12.0

BattleHandlers::EOREffectAbility.add(:NOXIOUS,
  proc { |ability, battler, battle|
      anyPresent = false
      battler.eachOther do
          anyPresent = true
          break
      end
      next unless anyPresent
      battler.showMyAbilitySplash(ability)
      battler.eachOther do |b|
          if b.takesIndirectDamage?(true)
              battle.pbDisplay(_INTL("{1} is hurt by the noxious presence!", b.pbThis))
              b.applyFractionalDamage(NOXIOUS_DAMAGE_FRACTION, false)
          end
      end
      battler.hideMyAbilitySplash
  }
)
