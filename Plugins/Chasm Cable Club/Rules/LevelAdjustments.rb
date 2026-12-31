# Base class for a .rules file's "LevelAdjustment" key, which changes Pokemon's
# levels for the length of a battle. A .rules file names one of the subclasses
# below, not this. PokemonRules.rb's header explains their builder_* methods.
#
# Both teams are always adjusted the same way, since both are real players and
# anything else would be unfair. Battle Frontier's Rules/LevelAdjustments.rb has
# a version that adjusts only the enemy trainer's team.
class LevelAdjustment
    # level is the level a subclass adjusts to, clamped to the game's range, or
    # nil for one that takes none.
    def initialize(level = nil)
        @level = level&.clamp(1, GameData::GrowthRate.max_level)
    end

    # Leaves every level as it is.
    def getAdjustment(thisTeam, _otherTeam)
        return thisTeam.map(&:level)
    end

    def getOldExp(team1, _team2)
        ret = []
        team1.each_with_index { |pkmn, i| ret[i] = pkmn.exp }
        return ret
    end

    def unadjustLevels(team1, team2, adjustments)
        team1.each_with_index do |pkmn, i|
            next if !adjustments[0][i] || pkmn.exp == adjustments[0][i]
            pkmn.exp = adjustments[0][i]
            pkmn.calc_stats
        end
        team2.each_with_index do |pkmn, i|
            next if !adjustments[1][i] || pkmn.exp == adjustments[1][i]
            pkmn.exp = adjustments[1][i]
            pkmn.calc_stats
        end
    end

    def adjustLevels(team1, team2)
        ret = [getOldExp(team1, team2), getOldExp(team2, team1)]
        adj1 = getAdjustment(team1, team2)
        adj2 = getAdjustment(team2, team1)
        team1.each_with_index do |pkmn, i|
            next if pkmn.level == adj1[i]
            pkmn.level = adj1[i]
            pkmn.calc_stats
        end
        team2.each_with_index do |pkmn, i|
            next if pkmn.level == adj2[i]
            pkmn.level = adj2[i]
            pkmn.calc_stats
        end
        return ret
    end
end

# Extending this registers a class in LevelAdjustmentMetadata.classes. A .rules
# file or a ruleset sent over the network can only name classes in that list, so
# Battle Frontier's enemy-only classes must not extend this.
module LevelAdjustmentMetadata
    @classes = []

    # Every class that extended this, in load order.
    def self.classes
        return @classes.dup.freeze
    end

    def self.extended(base)
        @classes.push(base)
    end
end

# LevelAdjustment = FixedLevelAdjustment,70
# Sets every Pokemon on both teams to exactly the given level.
class FixedLevelAdjustment < LevelAdjustment
    extend LevelAdjustmentMetadata

    def self.builder_name; _INTL("Fixed Level"); end
    def self.builder_desc; _INTL("Sets every Pokémon to exactly this level."); end
    def self.builder_args; [[:level, _INTL("Level")]]; end

    def getAdjustment(thisTeam, _otherTeam)
        return Array.new(thisTeam.length, @level)
    end
end

# LevelAdjustment = CappedLevelAdjustment,50
# Lowers any Pokemon on either team above the given level down to it; leaves
# Pokemon already at or below it untouched.
class CappedLevelAdjustment < LevelAdjustment
    extend LevelAdjustmentMetadata

    def self.builder_name; _INTL("Level Cap"); end
    def self.builder_desc; _INTL("Lowers Pokémon above this level down to it."); end
    def self.builder_args; [[:level, _INTL("Level cap")]]; end

    def getAdjustment(thisTeam, _otherTeam)
        return thisTeam.map { |pkmn| [pkmn.level, @level].min }
    end
end

# LevelAdjustment = LevelBalanceAdjustment
# Scales each Pokemon's level inversely with its base stat total, so a
# weaker species gets a level boost and a stronger one gets a level
# handicap - evening out matchups based on species choice alone rather than
# real EXP/training. Anchored to the weakest and strongest base stat totals
# found across every species in this game's PBS data (195 and 720): the
# weakest gets the level cap, the strongest gets LEVEL_SPREAD below it, and
# everything else is linearly interpolated (and clamped) between the two.
class LevelBalanceAdjustment < LevelAdjustment
    extend LevelAdjustmentMetadata

    WEAKEST_BST   = 195
    STRONGEST_BST = 720
    LEVEL_SPREAD  = 30

    def self.builder_name; _INTL("Level Balance"); end
    def self.builder_desc; _INTL("Scales levels inversely with base stat total."); end
    def self.builder_args; []; end

    def getAdjustment(thisTeam, _otherTeam)
        maxLevel = GameData::GrowthRate.max_level
        minLevel = maxLevel - LEVEL_SPREAD
        slope = LEVEL_SPREAD.to_f / (STRONGEST_BST - WEAKEST_BST)
        ret = []
        thisTeam.each_with_index do |pkmn, i|
            bst = 0
            pkmn.baseStats.each_value { |s| bst += s }
            ret[i] = (maxLevel - ((bst - WEAKEST_BST) * slope)).round.clamp(minLevel, maxLevel)
        end
        return ret
    end
end
