########################################################################
# Foe faint abilities
########################################################################

BattleHandlers::UserAbilityEndOfMove.add(:MOXIE,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.tryRaiseStat(:ATTACK, user, increment: numFainted * 2, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:HUBRIS,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.tryRaiseStat(:SPECIAL_ATTACK, user, increment: numFainted * 2, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.copy(:MOXIE, :CHILLINGNEIGH)

BattleHandlers::UserAbilityEndOfMove.copy(:HUBRIS, :GRIMNEIGH)

BattleHandlers::UserAbilityEndOfMove.add(:FOLLOWTHROUGH,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.tryRaiseStat(:SPEED, user, increment: numFainted * 2, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:OUTRIDER,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.pbRaiseMultipleStatSteps([:ATTACK, numFainted, :SPEED, numFainted], user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:OVERCHARGE,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.pbRaiseMultipleStatSteps([:SPECIAL_ATTACK, numFainted, :SPEED, numFainted], user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DOMINATING,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.pbRaiseMultipleStatSteps([:ATTACK, numFainted, :DEFENSE, numFainted], user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:WISEHUNTER,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.pbRaiseMultipleStatSteps([:SPECIAL_ATTACK, numFainted, :SPECIAL_DEFENSE, numFainted], user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DAUNTLESS,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      user.pbRaiseMultipleStatSteps([:ATTACK, numFainted, :SPECIAL_ATTACK, numFainted], user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:CITYRAZER,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next unless user.species == :GYARADOS
      next unless user.form == 0
      next unless move.id == :WATERFALL
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      battle.pbShowAbilitySplash(user, ability)
      user.pbChangeForm(1, _INTL("{1}'s anger cannot be sated! It enters its Rampage form!", user.pbThis))
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:VICTORYMOLT,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      next unless user.pbHasAnyStatus? || user.hasAlteredStatSteps?
      battle.pbShowAbilitySplash(user, ability)
      user.pbChangeForm(1, _INTL("{1} molts into a new shell!", user.pbThis))
      battle.pbAnimation(:REFRESH, user, nil)
      user.pbCureStatus(true)
      if user.hasAlteredStatSteps?
          battle.pbDisplay(_INTL("{1}'s stat changes were removed!", user.pbThis))
          user.pbResetStatSteps
      end
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:JOYOUSSORROW,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      battle.forceUseMove(user, :WISH, user.index, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ASONEICE,
  proc { |_ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0 || !user.pbCanRaiseStatStep?(:ATTACK, user) || user.fainted?
      battle.pbShowAbilitySplash(user, :CHILLINGNEIGH)
      user.pbRaiseStatStep(:ATTACK, numFainted, user)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ASONEGHOST,
  proc { |_ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0 || !user.pbCanRaiseStatStep?(:SPECIAL_ATTACK, user) || user.fainted?
      battle.pbShowAbilitySplash(user, :GRIMNEIGH)
      user.pbRaiseStatStep(:SPECIAL_ATTACK, numFainted, user)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:RECLAMATION,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      next unless user.recyclableItem
      next if user.hasItem?(user.recyclableItem)
      recyclingMsg = _INTL("{1} reclaims its {2}!", user.pbThis, getItemName(user.recyclableItem))
      user.recycleItem(recyclingMsg: recyclingMsg, ability: ability)
  }
)

########################################################################
# Weather setting abilities
########################################################################

BattleHandlers::UserAbilityEndOfMove.add(:GALLOPINGSTORM,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Rainstorm, user, battle, false, true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SUMMERSZENITH,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Sunshine, user, battle, false, true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DEADOFWINTER,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Hail, user, battle, false, true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DUSTYTRAIL,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Sandstorm, user, battle, false, true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:UMBRALWAKE,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Moonglow, user, battle, false, true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:TENEBROUSCANTER,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless targets.any? { |b| b.damageState.fainted }
      pbBattleWeatherAbility(ability, :Eclipse, user, battle, false, true)
  }
)

########################################################################
# Other abilities
########################################################################

BattleHandlers::UserAbilityEndOfMove.add(:MAGICIAN,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      targets.each do |b|
          b.eachItem do |item|
              move.stealItem(user, b, item)
          end
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DEEPSTING,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next unless user.takesIndirectDamage?
      totalDamageDealt = 0
      targets.each do |target|
          next if target.damageState.unaffected
          totalDamageDealt = target.damageState.totalHPLost
      end
      next if totalDamageDealt <= 0
      amt = (totalDamageDealt / 4.0).round
      amt = 1 if amt < 1
      battle.pbShowAbilitySplash(user, ability)
      user.pbReduceHP(amt, false)
      battle.pbDisplay(_INTL("{1} is damaged by recoil!", user.pbThis))
      battle.pbHideAbilitySplash(user)
      user.pbItemHPHealCheck
      user.pbFaint if user.fainted?
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:GILD,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      targets.each do |b|
          next unless b.hasAnyItem?
          next unless move.knockOffItems(user, b, ability: ability) do |_itemRemoved, itemName|
              battle.pbDisplay(_INTL("{1} turned {2}'s {3} into gold!", user.pbThis, b.pbThis(true), itemName))
              user.generateMoney(8)
          end
          break
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SPACEINTERLOPER,
  proc { |ability, user, targets, _move, _battle|
      user.pbRecoverHPFromMultiDrain(targets, 0.25, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SPARESCALES,
  proc { |ability, user, _targets, move, _battle, _switchedBattlers|
      next unless move.calcTypes.intersect?(%i[GRASS GROUND STEEL])
      healingMessage = _INTL("{1} gathered up material.", user.pbThis)
      user.applyFractionalHealing(1.0 / 5.0, ability: ability, customMessage: healingMessage, canOverheal: true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:POWERLIFTER,
  proc { |ability, user, targets, move, _battle, switchedBattlers|
      next if user.dummy
      next unless move.physicalMove?
      move.forceOutTargets(user, targets, switchedBattlers, substituteBlocks: true, random: false, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:FLUSTERFLOCK,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      battle.pbShowAbilitySplash(user, ability)
      user.applyDizzy(user)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.copy(:FLUSTERFLOCK, :HEADACHE)

BattleHandlers::UserAbilityEndOfMove.add(:DYNAMO,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next if user.dummy
      next if move.damagingMove?
      next if user.effectActive?(:EnergyCharge)
      battle.pbShowAbilitySplash(user, ability)
      battle.pbAnimation(:CHARGE, user, nil, 0)
      user.applyEffect(:EnergyCharge)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:LEADSINGER,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next if battle.foretoldMove
      next unless move.soundMove?
      next if user.effectActive?(:FollowMe)
      battle.pbShowAbilitySplash(user, ability)
      maxFollowMe = 0
      user.eachAlly do |b|
          next if b.effects[:FollowMe] <= maxFollowMe
          maxFollowMe = b.effects[:FollowMe]
      end
      user.applyEffect(:FollowMe, maxFollowMe + 1)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:MIDNIGHTOIL,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next if user.dummy
      next if move.damagingMove?
      next unless battle.moonGlowing?
      battle.pbShowAbilitySplash(user, ability)
      battle.extendWeather(1)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ICEQUEEN,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next unless battle.icy?
      user.pbRecoverHPFromMultiDrain(targets, 0.50, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SANDBANKBRUTE,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next unless battle.sandy?
      user.pbRecoverHPFromMultiDrain(targets, 0.25, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ASTRALHARVEST,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next unless battle.eclipsed?
      user.pbRecoverHPFromMultiDrain(targets, 0.50, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SILVERSENSE,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      user.pbRecoverHPFromMultiDrain(targets, 0.50, user: user, ability: ability, onlyCriticalDamage: true)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:TORPORSAP,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      asleepTargets = []
      targets.each do |target|
          next unless target.asleep?
          asleepTargets.push(target)
      end
      next if asleepTargets.empty?
      user.pbRecoverHPFromMultiDrain(asleepTargets, 0.50, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:VICIOUSCYCLE,
  proc { |ability, user, targets, move, _battle, _switchedBattlers, aiCheck|
      next if user.dummy
      next unless move.damagingMove?
      next unless move.calcTypes.include?(:DRAGON)
      # AI learns ability if move spreads or drain happens
      user.aiLearnsAbility(ability) if !aiCheck && (targets.size > 1 || user.hp != user.totalhp)
      user.pbRecoverHPFromMultiDrain(targets, 0.33, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:HORDETACTICS,
  proc { |ability, user, targets, move, _battle, _switchedBattlers, aiCheck|
      next if user.dummy
      next unless move.damagingMove?
      next unless move.calcTypes.include?(:NORMAL)
      # AI learns ability if move spreads or drain happens
      user.aiLearnsAbility(ability) if !aiCheck && (targets.size > 1 || user.hp != user.totalhp)
      user.pbRecoverHPFromMultiDrain(targets, 0.33, user: user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:AFTERSHOCK,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers, _aiCheck|
      next if user.dummy
      next if user.effectActive?(:AftershockUsedFlag)
      next unless move.damagingMove?
      next unless move.calcTypes.include?(:GROUND)
      user.effects[:AftershockMoveId] = move.id
      user.effects[:AftershockTarget] = targets[0].index
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:COREPROVENANCE,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next if move.damagingMove?
      next unless user.pbOwnSide.effectActive?(:ErodedRock)
      rockCount = user.pbOwnSide.countEffect(:ErodedRock)
      battle.pbShowAbilitySplash(user, ability)
      user.pbOwnSide.disableEffect(:ErodedRock)
      user.applyFractionalHealing(rockCount.to_f / 4.0)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:FEELTHEBURN,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next if user.burned?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      battle.pbShowAbilitySplash(user, ability)
      user.applyBurn(user)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:COLDCALCULATION,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next if user.frostbitten?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      battle.pbShowAbilitySplash(user, ability)
      user.applyFrostbite(user)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:STEEPMOMENTUM,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      user.effects[:SteepMomentumDealtDamage] = true
      next unless user.hasRaisedStatSteps?
      battle.pbShowAbilitySplash(user, ability)
      user.pbResetRaisedStatSteps
      battle.pbDisplay(_INTL("{1}'s stat changes were reset!", user.pbThis))
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:IRREFUTABLE,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      nveHits = 0
      targets.each do |b|
          next if b.damageState.unaffected
          next unless Effectiveness.not_very_effective?(b.damageState.typeMod)
          nveHits += 1
      end
      next unless nveHits > 0
      user.tryRaiseStat(:ATTACK, user, increment: nveHits * 2, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:OVERTHINKING,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.specialMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      user.tryLowerStat(:SPECIAL_ATTACK, user, ability: ability)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:FUELHUNGRY,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      if move.physicalMove?
          user.tryLowerStat(:ATTACK, user, increment: 2, ability: ability)
      elsif move.specialMove?
          user.tryLowerStat(:SPECIAL_ATTACK, user, increment: 2, ability: ability)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SIRENSONG,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next unless move.soundMove?
      foes = []
      user.eachOpposing { |b| foes << b }
      next if foes.empty?
      battle.pbShowAbilitySplash(user, ability)
      foes.each do |b|
          if b.pbAttack > b.pbSpAtk
              b.tryLowerStat(:ATTACK, user, increment: 1, showFailMsg: true)
          else
              b.tryLowerStat(:SPECIAL_ATTACK, user, increment: 1, showFailMsg: true)
          end
      end
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:BOGGLINGBOLERO,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next unless move.danceMove?
      foes = []
      user.eachOpposing { |b| foes << b }
      next if foes.empty?
      battle.pbShowAbilitySplash(user, ability)
      foes.each do |b|
          if b.pbAttack > b.pbSpAtk
              b.tryLowerStat(:ATTACK, user, increment: 2, showFailMsg: true)
          else
              b.tryLowerStat(:SPECIAL_ATTACK, user, increment: 2, showFailMsg: true)
          end
      end
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:BELLOWER,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next unless move.soundMove?
      foes = []
      user.eachOpposing { |b| foes << b }
      next if foes.empty?
      battle.pbShowAbilitySplash(user, ability)
      foes.each do |b|
          b.applyEffect(:Torment)
      end
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:VANDAL,
  proc { |ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      clothingItemProc = proc do |item|
          GameData::Item.get(item).is_clothing?
      end
      targets.each do |b|
          move.knockOffItems(user, b, ability: ability, validItemProc: clothingItemProc)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:FATIGUED,
  proc { |_ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything
      battle.forceUseMove(user, :REST)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:HYBRIDFIGHTER,
  proc { |ability, user, targets, move, battle, switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      hitAnything = false
      targets.each do |b|
          next if b.damageState.unaffected
          hitAnything = true
          break
      end
      next unless hitAnything

      previousMoveID = user.moveUsageHistory[1] || nil
      currentMoveID = user.moveUsageHistory[0] || nil

      next if currentMoveID.nil?
      next if previousMoveID.nil?

      previousMoveData = battle.getBattleMoveInstanceFromID(previousMoveID)
      currentMoveData = battle.getBattleMoveInstanceFromID(currentMoveID)

      if previousMoveData.kickingMove? && currentMoveData.bitingMove?
          user.showMyAbilitySplash(ability)
          if user.healthCapped?
              battle.pbDisplay(_INTL("{1}'s HP is full!", user.pbThis))
          else
              user.applyFractionalHealing(1.0 / 4.0)
          end
          user.hideMyAbilitySplash
      elsif previousMoveData.punchingMove? && currentMoveData.kickingMove?
          user.showMyAbilitySplash(ability)
          move.switchOutUser(user, switchedBattlers)
          user.hideMyAbilitySplash
      elsif previousMoveData.bitingMove? && currentMoveData.punchingMove?
          targets.each do |target|
              target.pbLowerMultipleStatSteps(ATTACKING_STATS_2, user, ability: ability)
          end
      elsif previousMoveData.bitingMove? && currentMoveData.kickingMove?
          user.tryRaiseStat(:SPEED, user, increment: 2, ability: ability)
      elsif previousMoveData.kickingMove? && currentMoveData.punchingMove?
          user.showMyAbilitySplash(ability)
          targets.each do |target|
              target.applyNumb if target.canNumb?(user, true)
          end
          user.hideMyAbilitySplash
      elsif previousMoveData.punchingMove? && currentMoveData.bitingMove?
          user.showMyAbilitySplash(ability)
          if user.effectActive?(:EnergyCharge)
              battle.pbDisplay(_INTL("But {1} is already energized...", user.pbThis(true)))
          else
              battle.pbAnimation(:CHARGE, user, nil)
              user.applyEffect(:EnergyCharge)
          end
          user.hideMyAbilitySplash
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:OFFENSIVE,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next unless user.firstTurn?
      targets.each do |b|
          next if b.fainted?
          next if b.damageState.calcDamage == 0 || b.damageState.substitute
          b.pbFlinch
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:BLINDING,
  proc { |ability, user, _targets, move, battle, _switchedBattlers|
      next unless move.lightMove?
      foes = []
      user.eachOpposing { |b| foes << b }
      next if foes.empty?
      battle.pbShowAbilitySplash(user, ability)
      foes.each do |b|
          b.tryLowerStat(:SPECIAL_DEFENSE, user, increment: 1, showFailMsg: true)
      end
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:TANGLINGVINES,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers|
      next unless move.damagingMove?
      targets.each do |b|
          next if b.fainted?
          next if b.damageState.missed || b.damageState.unaffected
          if b.pointsAt?(:TanglingVines, user)
              b.disableEffect(:TanglingVines)
          end
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:FRIGHTENINGFANGS,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.bitingMove?
      targets.each do |b|
          next if b.fainted?
          next if b.damageState.missed || b.damageState.unaffected
          battle.pbShowAbilitySplash(user, ability)
          if b.pbAttack > b.pbSpAtk
              b.tryLowerStat(:ATTACK, user, increment: 2, showFailMsg: true)
          else
              b.tryLowerStat(:SPECIAL_ATTACK, user, increment: 2, showFailMsg: true)
          end
          battle.pbHideAbilitySplash(user)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:KARMICBALANCE,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      unchangedKarma = false
      targets.each do |b|
          unchangedKarma = true if b.damageState.missed || b.damageState.unaffected
      end
      next if unchangedKarma
      if move.damagingMove?
          user.pbLowerMultipleStatSteps(ATTACKING_STATS_2, user, ability: ability)
          user.pbRaiseMultipleStatSteps(DEFENDING_STATS_2, user, ability: ability)
      elsif move.statusMove?
          user.pbLowerMultipleStatSteps(DEFENDING_STATS_2, user, ability: ability)
          user.pbRaiseMultipleStatSteps(ATTACKING_STATS_2, user, ability: ability)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:HITANDRUN,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      next unless targets.any? { |b| !b.damageState.unaffected && b.damageState.totalCalcedDamage < b.totalhp / 2 }
      user.applyEffect(:HitAndRunSwitch)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ACTIONSTAR,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if user.effectActive?(:ActionStar)

      ability_proc = false
      targets.each do |b|
          next if b.damageState.unaffected
          next unless Effectiveness.super_effective?(b.damageState.typeMod)
          ability_proc = true
          break
      end
      next unless ability_proc

      battle.pbShowAbilitySplash(user, ability)
      user.applyEffect(:ActionStar)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:DISCOMBOBULATOR,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      targets.each { |target|
          next unless target.movedThisRound?
          next unless target.effectActive?(:Flinch)
          next if target.effectActive?(:FlinchImmunity)
          battle.pbShowAbilitySplash(user, ability)
          target.applyEffect(:FlinchNextTurn)
          battle.pbHideAbilitySplash(user)
      }
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:HEROSJOURNEY,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      if targets.any? { |b| b.damageState.fainted && b.opposes?(user) } && !user.pbOwnSide.effectActive?(:HerosJourneyKO)
          battle.pbShowAbilitySplash(user, ability)
          battle.pbDisplay(_INTL("{1} vanquishes its opponents!", user.pbThis))
          user.pbOwnSide.applyEffect(:HerosJourneyKO)
          battle.pbHideAbilitySplash(user)
      end
      if move.statusMove? && !user.pbOwnSide.effectActive?(:HerosJourneyStatus)
          battle.pbShowAbilitySplash(user, ability)
          battle.pbDisplay(_INTL("{1} draws strength from wisdom!", user.pbThis))
          user.pbOwnSide.applyEffect(:HerosJourneyStatus)
          battle.pbHideAbilitySplash(user)
      end
      checkHerosJourney(battle, user)
  }
)

def checkHerosJourney(battle, battler)
    return unless battler.hasActiveAbility?(:HEROSJOURNEY)
    return unless battler.countsAs?(:KELDEO)
    return unless battler.form == 0
    return unless battler.pbOwnSide.effectActive?(:HerosJourneyKO)
    return unless battler.pbOwnSide.effectActive?(:HerosJourneyStatus)
    return unless battler.pbOwnSide.effectActive?(:HerosJourneyRevenge)
    battler.showMyAbilitySplash(:HEROSJOURNEY)
    battle.pbDisplay(_INTL("A fierce resolution gathers around {1}!", battler.pbThis))
    battler.applyFractionalHealing(1.0)
    battler.pbChangeForm(1, _INTL("{1} transformed!", battler.pbThis))
    battler.hideMyAbilitySplash
end

BattleHandlers::UserAbilityEndOfMove.add(:RAGEMANEUVERS,
  proc { |ability, user, _targets, move, battle|
      next unless move.rampagingMove?
      next unless user.effectActive?(:Rampaging)
      battle.pbShowAbilitySplash(user, ability)
      battle.pbDisplay(_INTL("{1} keeps cool, and can switch between rampaging moves!", user.pbThis))
      user.applyEffect(:RampageLocked)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:REMANENTVOLTAGE,
  proc { |ability, user, _targets, move, battle|
      next unless move.exhaustingMove?
      next unless user.effectActive?(move.exhaustionTracker)
      battle.pbShowAbilitySplash(user, ability)
      battle.pbDisplay(_INTL("Leftover energy runs through {1} despite exhaustion!", user.pbThis(true)))
      user.applyEffect(:BypassExhaustion)
      user.applyEffect(:TypeRestricted, :ELECTRIC)
      user.applyEffect(:TypeRestrictedTurns, 2)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:PRIMEVALMEGALAUNCHER,
  proc { |_ability, _user, targets, move, _battle|
      next unless move.pulseMove?
      targets.each do |t|
          next if t.damageState.fainted
          next if t.damageState.unaffected
          t.applyEffect(:IncomingDamageTurns, 2)
          t.applyEffect(:IncomingDamageAmount, (t.damageState.totalHPLost / 10.0).ceil)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:MARIACHI,
  proc { |ability, user, _targets, move, _battle, _switchedBattlers|
      if move.danceMove?
          healingMessage = _INTL("{1} dances a healing rhythm!", user.pbThis)
          user.applyFractionalHealing(1.0 / 5.0, ability: ability, customMessage: healingMessage, canOverheal: true)
      elsif move.soundMove?
          user.tryRaiseStat(:SPECIAL_ATTACK, user, increment: 1, ability: ability)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:PROBEWEAKNESS,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      targets.each do |b|
          next if b.damageState.unaffected
          next if b.damageState.critical
          next unless move.allowedToRandomCrit?(user, b)
          battle.pbShowAbilitySplash(user, ability)
          user.incrementEffect(:ProbeWeakness)
          battle.pbDisplay(_INTL("{1} sharpens its instincts, doubling its critical hit chance!", user.pbThis))
          battle.pbHideAbilitySplash(user)
          break
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:EONASSIST,
  proc { |ability, user, targets, move, battle, _switchedBattlers|
      next unless move.statusMove?
      next unless move.buffsAllies? || move.target == :NearAlly
      allies = []
      battle.eachSameSideBattler(user) do |b|
          next if b.index == user.index
          next unless move.buffsAllies? || targets.include?(b)
          next if b.hasItem?(:EONDEW)
          unremovableItem = false
          b.eachItem do |item|
              unremovableItem = true unless move.canRemoveItem?(user, b, item)
          end
          next if unremovableItem
          allies.push(b)
      end
      next if allies.empty?
      battle.pbShowAbilitySplash(user, ability)
      allies.each do |ally|
          ally.items.clone.each do |item|
              ally.removeItem(item)
          end
          ally.giveItem(:EONDEW)
      end
      battle.pbDisplay(_INTL("{1} manifested Eon Dew!", user.pbThis))
      battle.pbHideAbilitySplash(user)
  }
)

#########################################
# Swords of Justice Abilities
#########################################

BattleHandlers::UserAbilityEndOfMove.add(:SPRIGHORNSTYLE,
  proc { |ability, user, targets, move, battle|
      next if user.fainted?
      next if move.statusMove?
      showAbilitySplash = false
      if targets.any? { |target| target.effectActive?(:SprigHorn) && !(target.damageState.missed || target.damageState.unaffected) }
          battle.pbShowAbilitySplash(user, ability)
          showAbilitySplash = true
      end
      targets.each do |target|
          next if target.damageState.missed || target.damageState.unaffected
          if target.effectActive?(:SprigHorn)
              if !target.effectActive?(:Binding)
                  trappingDuration = 3
                  trappingDuration *= 2 if user.hasActiveItem?(:GRIPCLAW)
                  battle.pbDisplay(_INTL("{1} is caught in vines!", target.pbThis))
                  target.applyEffect(:Binding, applyEffectDurationModifiers(trappingDuration, user))
                  target.applyEffect(:TrappingAbility, :SPRIGHORNSTYLE)
                  target.pointAt(:TrappingUser, user)
              end
              user.pbRecoverHP(user.totalhp / 3.0, canOverheal: true)
              battle.pbHideAbilitySplash(user)
              target.disableEffect(:SprigHorn)
          else
              target.applyEffect(:SprigHorn)
          end
      end
      if showAbilitySplash
          battle.pbHideAbilitySplash(user)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SCYTHEHORNSTYLE,
  proc { |ability, user, targets, move, battle|
      next if user.fainted?
      next if move.statusMove?
      showAbilitySplash = false
      if targets.any? { |target| target.effectActive?(:ScytheHorn) && !(target.damageState.missed || target.damageState.unaffected) }
          battle.pbShowAbilitySplash(user, ability)
          showAbilitySplash = true
      end
      targets.each do |target|
          next if target.damageState.missed || target.damageState.unaffected
          if target.effectActive?(:ScytheHorn)
              target.applyEffect(:Fracture, applyEffectDurationModifiers(DEFAULT_FRACTURE_DURATION, user))
              if !user.pbOpposingSide.effectActive?(:StealthRock)
                  battle.pbAnimation(:STEALTHROCK, user, nil)
                  user.pbOpposingSide.applyEffect(:StealthRock)
              end
              target.disableEffect(:ScytheHorn)
          else
              target.applyEffect(:ScytheHorn)
          end
      end
      if showAbilitySplash
          battle.pbHideAbilitySplash(user)
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:SWORDHORNSTYLE,
  proc { |ability, user, targets, move, battle|
      next if user.fainted?
      next if move.statusMove?
      showAbilitySplash = false
      if targets.any? { |target| target.effectActive?(:SwordHorn) && !(target.damageState.missed || target.damageState.unaffected) }
          battle.pbShowAbilitySplash(user, ability)
          showAbilitySplash = true
      end
      targets.each do |target|
          next if target.damageState.missed || target.damageState.unaffected
          if target.effectActive?(:SwordHorn)
              target.pbInflictStatus(:NUMB, 0, nil, user) if target.pbCanInflictStatus?(:NUMB, user, true)
              unless user.pbOwnSide.effectActive?(:Sanctuary)
                  battle.pbAnimation(:SANCTUARY, user, nil)
                  user.pbOwnSide.applyEffect(:Sanctuary, user.getScreenDuration(3))
              end
              target.disableEffect(:SwordHorn)
          else
              target.applyEffect(:SwordHorn)
          end
      end
      if showAbilitySplash
          battle.pbHideAbilitySplash(user)
      end
  }
)

############################################
# Ability Code for cut or unused abilities
############################################

BattleHandlers::UserAbilityEndOfMove.add(:BEASTBOOST,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      userStats = user.plainStats
      highestStatValue = 0
      userStats.each_value { |value| highestStatValue = value if highestStatValue < value }
      GameData::Stat.each_main_battle do |s|
          next if userStats[s.id] < highestStatValue
          stat = s.id
          user.tryRaiseStat(stat, user, increment: numFainted, ability: ability)
          break
      end
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:ETERNALWINTER,
  proc { |ability, user, targets, _move, battle, _switchedBattlers|
      next if battle.pbAllFainted?(user.idxOpposingSide)
      next unless battle.icy?
      numFainted = 0
      targets.each { |b| numFainted += 1 if b.damageState.fainted }
      next if numFainted == 0
      battle.pbShowAbilitySplash(user, ability)
      battle.extendWeather(numFainted * 2)
      battle.pbHideAbilitySplash(user)
  }
)

BattleHandlers::UserAbilityEndOfMove.add(:STUPEFYING,
  proc { |_ability, user, targets, move, _battle, _switchedBattlers|
      next if user.dummy
      next unless move.damagingMove?
      targets.each do |target|
          next unless target.knockedBelowHalf?
          target.applyDizzy(user) if target.canDizzy?(user, true)
      end
  }
)
