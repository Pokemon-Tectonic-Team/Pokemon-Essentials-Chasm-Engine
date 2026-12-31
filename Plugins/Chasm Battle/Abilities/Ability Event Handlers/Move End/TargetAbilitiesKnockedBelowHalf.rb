BattleHandlers::TargetAbilityKnockedBelowHalf.add(:VENGEANCE,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        battle.pbShowAbilitySplash(target, ability)
        user.applyFractionalDamage(1.0 / 4.0) if user.takesIndirectDamage?(true)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:BRILLIANTFLURRY,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        user.pbLowerMultipleStatSteps(ALL_STATS_1, target, ability: ability)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:BIOHAZARD,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        battle.pbShowAbilitySplash(target, ability)
        user.tryLowerStat(user.highestStat, target, increment: 4, move: move)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:STICKYMOLD,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.leeched?
        battle.pbShowAbilitySplash(target, ability)
        user.applyLeeched(target) if user.canLeech?(target, true)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:MOISTSKIN,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.waterlogged?
        battle.pbShowAbilitySplash(target, ability)
        user.applyWaterlog(target) if user.canWaterlog?(target, true)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:WRATHINSTINCT,
    proc { |ability, target, user, move, _switched, battle|
        battle.forceUseMove(target, :DRAGONDANCE, ability: ability)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:EMERGENCYPOWER,
    proc { |ability, target, user, move, _switched, battle|
        battle.forceUseMove(target, :LIGHTNINGDANCE, ability: ability)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:MALICE,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.effectActive?(:Curse)
        battle.pbShowAbilitySplash(target, ability)
        user.applyEffect(:Curse)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:KARMA,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.effectActive?(:Jinxed)
        battle.pbShowAbilitySplash(target, ability)
        user.applyEffect(:Jinxed, applyEffectDurationModifiers(DEFAULT_JINX_DURATION, target))
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:DREAMYHAZE,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next unless user.canSleep?(target, true)
        next if user.effectActive?(:Yawn)
        battle.pbShowAbilitySplash(target, ability)
        user.applyEffect(:Yawn, 2)
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:AROMATIC,
    proc { |ability, target, user, move, _switched, battle|
        battle.forceUseMove(target, :AROMATHERAPY, ability: ability)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:SUDDENTURN,
    proc { |ability, target, user, move, _switched, battle|
        next if target.fainted?
        battle.forceUseMove(target, :RAPIDSPIN, user.index, ability: ability)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:SUGARCOATED,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.effectActive?(:SugarRush)
        battle.pbShowAbilitySplash(target, ability)
        user.applyEffect(:SugarRush, applyEffectDurationModifiers(DEFAULT_SUGAR_RUSH_DURATION, target))
        battle.pbHideAbilitySplash(target)
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:BERSERK,
    proc { |ability, target, user, move, _switched, battle|
        target.pbRaiseMultipleStatSteps(ATTACKING_STATS_2, target, ability: ability)
        next false
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:ADRENALINERUSH,
    proc { |ability, target, user, move, _switched, battle|
        target.tryRaiseStat(:SPEED, target, increment: 4, ability: ability)
        next false
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:REAWAKENEDPOWER,
    proc { |ability, target, user, move, _switched, battle|
        target.pbMaximizeStatStep(:SPECIAL_ATTACK, target, self, ability: ability)
        next false
    }
)

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:BATTLEHARDENED,
    proc { |ability, target, user, move, _switched, battle|
        next if target.effectActive?(:BattleHardened)
        target.pbRaiseMultipleStatSteps([:DEFENSE, 3, :SPECIAL_DEFENSE, 3], target, ability: ability)
        target.applyEffect(:BattleHardened)
        next false
    }
)

############################################
# Ability Code for cut or unused abilities
############################################

BattleHandlers::TargetAbilityKnockedBelowHalf.add(:SWORDBREAKER,
    proc { |ability, target, user, move, _switched, battle|
        next if user.dummy
        next if user.effectActive?(:Fracture)
        battle.pbShowAbilitySplash(target, ability)
        user.applyEffect(:Fracture, applyEffectDurationModifiers(DEFAULT_FRACTURE_DURATION, target))
        battle.pbHideAbilitySplash(target)
    }
)