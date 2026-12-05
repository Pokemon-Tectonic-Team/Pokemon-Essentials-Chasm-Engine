require_relative "../../../support/test_helper"

class PartyShowcaseRevealStateTest < Minitest::Test
    include RulesHelpers

    # Only what PokeXRayRevealState reads of a battle: the opponent's side (1) and what is known of
    # each of its Pokémon.
    class KnowledgeBattle
        attr_accessor :previewed_opponent_party
        attr_reader :usedInBattle

        def initialize(used_in_battle_side1)
            @usedInBattle = [[], used_in_battle_side1]
            @known_moves = Hash.new { |hash, id| hash[id] = [] }
        end

        def reveal_move(pokemon, move_id)
            @known_moves[pokemon.personalID] << move_id
        end

        def aiKnownMoves(pokemon) = @known_moves[pokemon.personalID]
        def aiKnownAbilities(_pokemon) = []
        def aiKnownItems(_pokemon) = []
    end

    Trainer = Struct.new(:party)

    def setup
        create_ability(id: :STATIC)
        create_species(id: :PIKACHU, abilities: [:STATIC])
        create_move(id: :THUNDERBOLT, total_pp: 15)
        create_move(id: :QUICKATTACK, total_pp: 30)
        create_item(id: :LIGHTBALL)
    end

    def test_full_knows_everything
        state = PokeXRayRevealState.full(pikachu)

        assert_equal [true, true, false, true, true, true],
            [state.known?, state.seen?, state.not_brought?, state.move_known?(:QUICKATTACK), state.ability_known?(:STATIC),
             state.item_known?(:LIGHTBALL)]
    end

    def test_with_no_preview_only_pokemon_sent_out_are_shown
        sent = pikachu
        battle = KnowledgeBattle.new([true, false])
        states = PokeXRayRevealState.compute_all(Trainer.new([sent, pikachu]), battle)

        assert_equal([[sent, true, false]], states.map { |state| [state.pokemon, state.seen?, state.not_brought?] })
    end

    def test_a_previewed_pokemon_not_sent_out_is_not_ruled_out_while_slots_are_unconfirmed
        sent = pikachu
        unsent = pikachu
        battle = KnowledgeBattle.new([true, false])
        battle.previewed_opponent_party = [sent, unsent]
        states = PokeXRayRevealState.compute_all(Trainer.new([sent, unsent]), battle)

        assert_equal([[true, false], [false, false]], states.map { |state| [state.seen?, state.not_brought?] })
    end

    # Bring 3, pick 2: once both picked Pokémon have been sent out, the third wasn't brought.
    def test_a_previewed_pokemon_is_ruled_out_once_every_slot_is_confirmed
        picked = [pikachu, pikachu]
        never_picked = pikachu
        battle = KnowledgeBattle.new([true, true])
        battle.previewed_opponent_party = picked + [never_picked]
        states = PokeXRayRevealState.compute_all(Trainer.new(picked), battle)

        assert_equal([[true, false], [true, false], [false, true]], states.map { |state| [state.seen?, state.not_brought?] })
    end

    def test_only_revealed_moves_abilities_and_items_are_known
        pokemon = pikachu
        battle = KnowledgeBattle.new([true])
        battle.reveal_move(pokemon, :THUNDERBOLT)
        state = PokeXRayRevealState.compute_all(Trainer.new([pokemon]), battle).first

        assert_equal [true, false, false, false],
            [state.move_known?(:THUNDERBOLT), state.move_known?(:QUICKATTACK), state.ability_known?(:STATIC), state.item_known?(:LIGHTBALL)]
    end

    private

    def pikachu
        make_pokemon(:PIKACHU, item: :LIGHTBALL, moves: [:THUNDERBOLT, :QUICKATTACK])
    end
end
