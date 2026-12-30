require_relative "../../../support/test_helper"

# pbSendOut: what a battle records of each Pokémon sent out.
class SendOutTest < Minitest::Test
    include RulesHelpers

    PokemonTemp = Struct.new(:regionalDexes)

    class Scene
        def pbSendOutBattlers(_sendOuts, _startBattle); end
        def pbResetMoveIndex(_index); end
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :Genderless)
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = Array.new(3) { make_pokemon(:EEVEE, level: 20) }
        opponent = NPCTrainer.new("Blue", :RIVAL)
        opponent.party = Array.new(3) { make_pokemon(:EEVEE, level: 20) }
        @battle = PokeBattle_Battle.new(Scene.new, $Trainer.party, opponent.party, $Trainer, opponent)
        @battle.internalBattle = false
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def send_out(battler_index, party_index)
        pokemon = @battle.pbParty(battler_index)[party_index]
        battler = @battle.battlers[battler_index] ||= PokeBattle_Battler.new(@battle, battler_index)
        battler.pbInitialize(pokemon, party_index)
        @battle.pbSendOut([[battler_index, pokemon]])
    end

    # By its place in the party, not on the field.
    def test_each_pokemon_sent_out_counts_as_used
        send_out(0, 0)
        send_out(1, 0)
        send_out(1, 2)

        assert_equal [[true, false, false], [true, false, true]], @battle.usedInBattle
    end
end
