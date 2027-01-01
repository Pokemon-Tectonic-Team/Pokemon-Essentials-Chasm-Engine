BattleHandlers::DamageCalcUserAbility.add(:ARCTICARIETTE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if aiCheck
          mults[:base_damage_multiplier] *= 13 / 10.0 if move.soundMove?
      elsif move.powerBoost
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:GALVANIZE,
  proc { |ability, user, _target, move, mults, _baseDmg, types, aiCheck|
      if aiCheck
          mults[:base_damage_multiplier] *= 13 / 10.0 if types.first == :ELECTRIC
      elsif move.powerBoost
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:NORMALIZE,
  proc { |ability, user, _target, move, mults, _baseDmg, types, aiCheck|
      if aiCheck
          mults[:base_damage_multiplier] *= 3 / 2.0 if types.first == :NORMAL
      elsif move.powerBoost
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:ANALYTIC,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if aiCheck
          mults[:base_damage_multiplier] *= 13 / 10.0 if target.pbSpeed < user.pbSpeed
      elsif (target.battle.choices[target.index][0] != :UseMove &&
            target.battle.choices[target.index][0] != :Shift) ||
            target.movedThisRound?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DEFEATIST,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      if user.belowHalfHealth?
          mults[:attack_multiplier] *= 1 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PERFECTIONIST,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      unless target.damageState.critical # TODO: Ai check
          mults[:final_damage_multiplier] *= 1 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:MEGALAUNCHER,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.pulseMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:MEGALAUNCHER, :PRIMEVALMEGALAUNCHER, :MANIFESTATION)

BattleHandlers::DamageCalcUserAbility.add(:EMANATION,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.pulseMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:LETEMHAVEIT,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.pulseMove?
          mults[:attack_multiplier] *= 5 / 4.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:FICKLEUNION,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.pulseMove?
          mults[:base_damage_multiplier] *= 3 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:ULTRABUSTER,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.pulseMove? || move.punchingMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:FADINGFURY,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.lightMove? || move.kickingMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:REFRACTIVE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.lightMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:RECKLESS,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.recoilMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:LINEBACKER,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.recoilMove?
          mults[:base_damage_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:HOOLIGAN,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.recoilMove? || move.soundMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STONEMANE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.recoilMove?
          mults[:base_damage_multiplier] *= 6 / 5.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BITEY,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.bitingMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STRONGJAW,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.bitingMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SHEERFORCE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.randomEffect?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TECHNICIAN,
  proc { |ability, user, target, move, mults, baseDmg, _types, aiCheck|
      if    user.index != target.index && move && move.id != :STRUGGLE &&
            baseDmg * mults[:base_damage_multiplier] <= 60
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:IRONFIST,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.punchingMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)
BattleHandlers::DamageCalcUserAbility.copy(:IRONFIST, :MYSTICFIST)

BattleHandlers::DamageCalcUserAbility.add(:KNUCKLEDUSTER,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.punchingMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SHIFTINGFIST,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.punchingMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BRISK,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.windMove?
          mults[:attack_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:GALEFORCE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.windMove?
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:LOUD,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.soundMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:LOUD, :TUNEDOUT, :LEADSINGER)

BattleHandlers::DamageCalcUserAbility.add(:EARSPLITTING,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.soundMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SWORDPLAY,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.sliceMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:SWORDPLAY, :RAZORSEDGE, :BLADEBRAINED)

BattleHandlers::DamageCalcUserAbility.add(:IRONHEEL,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.kickingMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:IRONHEEL, :HEAVYDUTYHOOVES)

BattleHandlers::DamageCalcUserAbility.add(:BEAMING,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.lightMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:RADIATE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.lightMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:WELLROUNDED,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.tagged?
          mults[:base_damage_multiplier] *= 6 / 5.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BADOMEN,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.foretoldMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SEER,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.foretoldMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:CREEPINGHORROR,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.foretoldMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:GORGING,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.healingMove?
          mults[:attack_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:EXPERTISE,
  proc { |ability, user, target, move, mults, _baseDmg, types, aiCheck|
      if Effectiveness.super_effective?(typeModToCheck(user.battle, types, user, target, move, aiCheck))
          mults[:final_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:EXPERTISE, :NEUROFORCE)

BattleHandlers::DamageCalcUserAbility.add(:TINTEDLENS,
  proc { |ability, user, target, move, mults, _baseDmg, types, aiCheck|
      if Effectiveness.resistant?(typeModToCheck(user.battle, types, user, target, move, aiCheck))
          mults[:final_damage_multiplier] *= 2
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SNIPER,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.damageState.critical # TODO: Ai check
          mults[:final_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:SNIPER, :PROBEWEAKNESS)

BattleHandlers::DamageCalcUserAbility.add(:LIMINAL,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.effectActive?(:SwitchedIn)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BIRDOFPREY,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.effectActive?(:SwitchedIn) || target.belowHalfHealth?
          mults[:attack_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:AFTERIMAGE,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.effectActive?(:SwitchedIn)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:QUARRELSOME,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      if user.firstTurn?
          mults[:attack_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STEELWORKER,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:STEEL)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SURFSUP,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:WATER)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:ERUDITE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:PSYCHIC)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:MULTITASKER,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:PSYCHIC)
          mults[:attack_multiplier] *= 27 / 20.0 # 1.35
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:EVENHANDED,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:FIGHTING)
          mults[:attack_multiplier] *= 27 / 20.0 # 1.35
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PECKINGORDER,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:FLYING)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TUNNELMAKER,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:GROUND)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SUBZERO,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:ICE)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PALEOLITHIC,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:ROCK)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SUPERALLOY,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:STEEL)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SCALDINGSMOKE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:POISON)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STEELYSPIRIT,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:STEEL)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:VERDANT,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:GRASS)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TOXICATTITUDE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:POISON)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:WATERBUBBLE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:WATER)
          mults[:attack_multiplier] *= 2
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:HUSTLE,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:attack_multiplier] *= 3 / 2.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DRAGONSMAW,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:DRAGON)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TRANSISTOR,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:ELECTRIC)
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:MIDNIGHTSUN,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.sunny? && types.include?(:DARK)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DARKENEDSKIES,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.sandy? && types.include?(:DARK)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:RAINPRISM,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.rainy? && types.include?(:FAIRY)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:WORLDQUAKE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.eclipsed? && types.include?(:GROUND)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TAIGATREKKER,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.icy? && types.include?(:GRASS)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PHASESHIFT,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if !user.lastMoveUsedTypes.empty? && types.first != user.lastMoveUsedTypes.first
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:ARMORPIERCING,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if  target.steps[:DEFENSE] > 0 ||
          target.steps[:SPECIAL_DEFENSE] > 0 ||
          target.protectedByScreen?
          mults[:base_damage_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TERRITORIAL,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.battle.pbWeather != :None
          mults[:attack_multiplier] *= 6 / 5.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DRAGONSLAYER,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.hasType?(:DRAGON)
          mults[:base_damage_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SPACEINTERLOPER,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:attack_multiplier] *= 1 / 2.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TIMEINTERLOPER,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:attack_multiplier] *= 3.0 / 4.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:GRIPSTRENGTH,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.function == "BindTarget3" # 3-turn DOT trapping moves
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

UNCONVENTIONAL_MOVE_CODES = %w[
    AttacksWithTargetsStats
    AttacksWithDefense
    AttacksWithSpDef
    DoesPhysicalDamage
    DoesSpecialDamage
    TargetsAttackDefends
    TargetsSpAtkDefends
].freeze

BattleHandlers::DamageCalcUserAbility.add(:UNCONVENTIONAL,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if UNCONVENTIONAL_MOVE_CODES.include?(move.function)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:AURORAPRISM,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.none? { |type| user.pbHasType?(type) }
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:FLEXIBLE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.none? { |type| user.pbHasType?(type) }
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:FIRSTSTRIKE,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      priority = user.battle.choices[user.index][4] || move.priority || nil
      if priority > 0
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:HARDFALL,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.pbHeight > user.pbHeight
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SCATHINGSYZYGY,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      if user.battle.eclipsed?
          mults[:base_damage_multiplier] *= 5 / 4.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BALLLIGHTNING,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      damageMult = 1.0
      if user.pbSpeed > target.pbSpeed
          speedMult = user.pbSpeed / target.pbSpeed.to_f
          speedMult = 2.0 if speedMult > 2.0
          damageMult += speedMult / 4.0
      end
      mults[:base_damage_multiplier] *= damageMult
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PREEMINENCE,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if user.pbSpeed > target.pbSpeed
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:VANDAL,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.hasAnyItem?
          mults[:attack_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:CLEANFREAK,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:attack_multiplier] *= 3 / 2.0 if user.pbHasAnyStatus?
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PUFFUP,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:attack_multiplier] *= 1 + (0.25 * user.countEffect(:Stockpile))
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:WREAKHAVOC,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.rampagingMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SLINKY,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.is_a?(PokeBattle_Move_TwoTurnAttackInvulnerable)
          mults[:base_damage_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PHANTASMAL,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.is_a?(PokeBattle_Move_TwoTurnAttackInvulnerable)
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:PITFIGHTER,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.trapped?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:HIVEMIND,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:BUG)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:RELUCTANTWARRIOR,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      if user.belowHalfHealth?
          mults[:attack_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TANGLINGVINES,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.pointsAt?(:TanglingVines, user)
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:ACTIONSTAR,
  proc { |ability, user, _target, move, mults, _baseDmg, types, aiCheck|
      next unless user.effectActive?(:ActionStar)
      next unless move.damagingMove?
      next unless types.include?(:NORMAL)
      mults[:base_damage_multiplier] *= 3 / 2.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SLUMBERFORCE,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.asleep?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BREAKTHROUGH,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 6 / 5.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.copy(:BREAKTHROUGH, :PRIMEVALBREAKTHROUGH)

BattleHandlers::DamageCalcUserAbility.add(:JUGGERNAUT,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 6 / 5.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STRAIGHTAHEAD,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 6 / 5.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:INSCRUTABLEORDERS,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 13 / 10.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:HAPHAZARD,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.accuracy < 100 || move.multiHitMove?
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:FUELHUNGRY,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 3 / 2.0
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BARRENBLOOD,
  proc { |ability, user, _target, _move, mults, _baseDmg, _type, aiCheck|
      if user.battle.sandy?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DEBRISFIELD,
  proc { |ability, user, _target, _move, mults, _baseDmg, type, aiCheck|
      if user.battle.sandy? && type == :ROCK
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:BLENDIN,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.blendInType && types.include?(user.blendInType)
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

############################################
# Ability Code for cut or unused abilities
############################################

BattleHandlers::DamageCalcUserAbility.add(:SHARPNESS,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if move.sliceMove?
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:STAKEOUT,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.effectActive?(:SwitchedIn)
          mults[:attack_multiplier] *= 2
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:UNCANNYCOLD,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:ICE)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SHOCKSTYLE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if types.include?(:FIGHTING)
          mults[:attack_multiplier] *= 1.5
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TIDALFORCE,
  proc { |ability, user, _target, _move, mults, _baseDmg, types, aiCheck|
      if user.battle.moonGlowing? && types.include?(:WATER)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:VARIETY,
  proc { |ability, user, _target, move, mults, _baseDmg, _types, aiCheck|
      if user.lastMoveUsed != move.id && !user.lastMoveFailed
          mults[:attack_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:RATTLEEM,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.effectActive?(:FlinchImmunity)
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TERRORIZE,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      mults[:base_damage_multiplier] *= 0.9
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:LATEBLOOMER,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if user.pbSpeed < target.pbSpeed
          mults[:base_damage_multiplier] *= 13 / 10.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:TEAMPLAYER,
  proc { |ability, user, _target, _move, mults, _baseDmg, _types, aiCheck|
      allyCount = 0
      user.eachAlly do |_b|
          allyCount += 1
      end
      mults[:attack_multiplier] *= (1 + (0.25 * allyCount))
      user.aiLearnsAbility(ability) unless aiCheck
  }
)

BattleHandlers::DamageCalcUserAbility.add(:SOULREAD,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.lastMoveUsedOffType?
          mults[:attack_multiplier] *= 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)

BattleHandlers::DamageCalcUserAbility.add(:DOUBLECHECK,
  proc { |ability, user, target, _move, mults, _baseDmg, _types, aiCheck|
      if target.tookDamage
          mults[:base_damage_multiplier] *= 3 / 2.0
          user.aiLearnsAbility(ability) unless aiCheck
      end
  }
)
