# A real PokeBattle_Battler whose state is set from keywords and whose queries that reach the
# battle, the Pokémon or the effect registry answer from those keywords instead. Each override
# takes the arguments of the game's method of that name, so callers reach it unchanged; most of
# those methods aren't loaded by the harness, so keep each signature in step with the game's
# source by hand. The ones that act on the
# battle (aiLearnsItem, applyEffect) record their calls in order. The effect methods not
# overridden here, such as disableEffect, are the game's, and need the effect to be registered.
class TestBattler < PokeBattle_Battler
    attr_reader :learned_items, :applied_effects

    def initialize(hp: 1, totalhp: 1, index: 0, effects: {}, boss: false, speed: 1, name: "Test", # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
                   hp_resistance: 1.0, fainted: false, moved: false, abilities: [], items: [],
                   unlosable_items: [], items_active: true, dummy: false, battle: nil, pokemon: nil, level: 1)
        @hp = hp
        @totalhp = totalhp
        @index = index
        @effects = effects
        @boss = boss
        @speed = speed
        @name = name
        @hp_resistance = hp_resistance
        @fainted = fainted
        @moved = moved
        @abilities = abilities
        @items = items
        @unlosable_items = unlosable_items
        @items_active = items_active
        @dummy = dummy
        @battle = battle
        @pokemon = pokemon
        @level = level
        @damageState = PokeBattle_DamageState.new
        @learned_items = []
        @applied_effects = []
        pbInitProcs
    end

    def pbSpeed(_aiCheck = false, _step = nil, afterSwitching: false, move: nil) # rubocop:disable Lint/UnusedMethodArgument -- keyword names match the game's signature
        @speed
    end

    def pbThis(_lowerCase = false)
        @name
    end

    def hpBasedEffectResistance
        @hp_resistance
    end

    def fainted?
        @fainted
    end

    def movedThisRound?
        @moved
    end

    def hasActiveAbility?(ability, _ignore_fainted = false, _checkingForAI = false, ignoreGas: false) # rubocop:disable Lint/UnusedMethodArgument -- keyword names match the game's signature
        @abilities.include?(ability)
    end

    # Active while effects holds a truthy value for the effect (any of them, given an array), never
    # while fainted unless ignoreFainted.
    def effectActive?(effect, ignoreFainted = false)
        return false if fainted? && !ignoreFainted
        Array(effect).any? { |each| @effects[each] }
    end

    def incrementEffect(effect, incrementAmount = 1)
        @effects[effect] = (@effects[effect] || 0) + incrementAmount
    end

    def dummy?
        @dummy
    end

    # Items: the items given, in order. They work unless items_active is false or the battler has
    # fainted; unlosable_items lists the ones the battler can't lose.

    attr_reader :items

    def hasItem?(checkitem)
        @items.find { |item| checkitem.is_a?(Array) ? checkitem.include?(item) : checkitem == item } || false
    end

    def itemActive?(ignoreFainted = false)
        return false if fainted? && !ignoreFainted
        @items_active
    end

    def hasActiveItem?(checkitem, ignore_fainted = false)
        return false unless itemActive?(ignore_fainted)
        hasItem?(checkitem)
    end

    def hasAnyItem?
        !@items.empty?
    end

    # Walks the live list, as the game's does, so removing an item while walking skips the next.
    def eachItem
        @items.each do |item|
            next unless item
            yield item
        end
    end

    def eachActiveItem(ignoreFainted = false, &)
        return unless itemActive?(ignoreFainted)
        eachItem(&)
    end

    def unlosableItem?(checkitem, _showMessages = false)
        @unlosable_items.include?(checkitem)
    end

    def giveItem(item, _stolen = false)
        @items.push(item)
    end

    def removeItem(item)
        itemIndex = @items.index(item)
        raise HarnessError, "#{pbThis} has no #{item} to remove" unless itemIndex
        @items.delete_at(itemIndex)
    end

    def aiLearnsItem(item)
        @learned_items << item
    end

    def applyEffect(effect, value = nil, _ignoreFainted = false)
        @applied_effects << [effect, value]
    end
end
