# How much of one Pokémon PokemonPartyShowcase_Scene may draw: everything (offline), or only
# what's been revealed so far in an online Cable Club match. Lets renderShowcaseInfo ask "is
# this known?" instead of branching on online/offline.
class PokeXRayRevealState
    attr_reader :pokemon

    def initialize(pokemon, known:, seen:, not_brought:, known_move_ids:, known_ability_ids:, known_item_ids:)
        @pokemon = pokemon
        @known = known
        @seen = seen
        @not_brought = not_brought
        @known_move_ids = known_move_ids
        @known_ability_ids = known_ability_ids
        @known_item_ids = known_item_ids
    end

    # Previewed or sent out. If not, its row is skipped like an empty party slot.
    def known?; @known; end

    # Sent out at least once. Style Points show only then, since they can be worked out
    # from its seen level and stats.
    def seen?; @seen; end

    # Every slot of the battle roster has been sent out, and this previewed Pokémon wasn't one.
    def not_brought?; @not_brought; end

    def move_known?(move_id); @known_move_ids.include?(move_id); end
    def ability_known?(ability_id); @known_ability_ids.include?(ability_id); end
    def item_known?(item_id); @known_item_ids.include?(item_id); end

    # Everything visible: offline battles and the overworld Poké X-Ray.
    def self.full(pokemon)
        moveIDs = pokemon.moves.map(&:id)
        moveIDs += pokemon.extraMoves if pokemon.hasExtraMoves?
        abilityIDs = pokemon.ability_id ? [pokemon.ability_id] : []
        abilityIDs += pokemon.extraAbilities if pokemon.hasExtraAbilities?
        return new(pokemon, known: true, seen: true, not_brought: false,
            known_move_ids: moveIDs, known_ability_ids: abilityIDs, known_item_ids: pokemon.items)
    end

    # One state per known Pokémon of an online opponent: every previewed Pokémon if there was
    # team preview, otherwise those sent out so far. The opponent is always side 1
    # (PokeBattle_CableClub.new puts their party in party2).
    def self.compute_all(trainer, battle)
        sideIndex = 1
        battleRoster = trainer.party
        previewedRoster = battle.previewed_opponent_party
        sentOutCount = battle.usedInBattle[sideIndex].count(true)
        capReached = sentOutCount >= battleRoster.length
        roster = previewedRoster || battleRoster.select { |pkmn| battle.usedInBattle[sideIndex][battleRoster.index(pkmn)] }
        return roster.map { |pokemon| compute(pokemon, battle, sideIndex, battleRoster, capReached) }
    end

    def self.compute(pokemon, battle, sideIndex, battleRoster, capReached)
        partyIndex = battleRoster.index { |pkmn| pkmn.personalID == pokemon.personalID }
        seen = !partyIndex.nil? && battle.usedInBattle[sideIndex][partyIndex]
        notBrought = !seen && capReached
        return new(pokemon, known: true, seen: seen, not_brought: notBrought,
            known_move_ids: battle.aiKnownMoves(pokemon),
            known_ability_ids: battle.aiKnownAbilities(pokemon),
            known_item_ids: battle.aiKnownItems(pokemon))
    end
end
