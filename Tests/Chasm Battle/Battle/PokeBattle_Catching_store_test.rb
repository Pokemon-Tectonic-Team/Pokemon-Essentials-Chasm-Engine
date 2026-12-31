require_relative "../../support/test_helper"

# Storing a catch at the battle's end, after the Pokédex: the nickname prompt, then where the catch
# goes when the party is full. (PokeBattleCatchingTest covers the rest of catching.)
class PokeBattleStoreCatchTest < Minitest::Test
    include RulesHelpers

    # Records each Pokémon the battle says has left it.
    class LeavingPeer
        attr_reader :left

        def initialize
            @left = []
        end

        def pbOnLeavingBattle(_battle, pkmn, usedInBattle, endBattle)
            @left.push([pkmn, usedInBattle, endBattle])
        end
    end

    # The player, whose Pokédex takes the catch and keeps nothing, too empty for the Mentor Moves
    # tutorial.
    class CatchingPlayer < NPCTrainer
        def pokedex = self
        def register(_pkmn) = nil
        def owned_count = 0
    end

    NamingScene = Struct.new(:nickname) do
        def pbNameEntry(_prompt, _pkmn) = nickname
    end

    # A battle won with one catch, every party member having fought holding an Oran Berry.
    class StoringBattle < PokeBattle_Battle
        attr_reader :peer, :initialItems

        def initialize(caught, battlers) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @caughtPokemon = [caught]
            @player = [$Trainer]
            @peer = LeavingPeer.new
            @scene = NamingScene.new("Spot")
            @usedInBattle = [$Trainer.party.map { true }]
            @initialItems = [$Trainer.party.map { [:ORANBERRY] }]
            @battlers = battlers
        end
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_item(id: :ORANBERRY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0)
        $Trainer = CatchingPlayer.new("Luna", :CHAMPION)
        @caught = make_pokemon(:PIDGEY, level: 5)
        @stored = []
    end

    def teardown
        $Trainer = $game_variables = nil
    end

    def fill_party(size = Settings::MAX_PARTY_SIZE)
        $Trainer.party = Array.new(size) { make_pokemon(:EEVEE, level: 20) }
    end

    # Answers the nickname and add-to-party prompts, then picks the party slot `choice` (-1 cancels).
    def store_catch(nickname: false, add: true, choice: -1, battlers: [])
        battle = StoringBattle.new(@caught, battlers)
        stubs = {
            pbDisplayWithFormatting: nil, pbDisplay: nil, registerNewPokemon: nil, incrementDexNavCounts: nil,
            promptToTakeItems: nil, evolutionButtonCheck: nil,
            pbDisplayConfirm: nickname, pbDisplayConfirmSerious: add,
            pbChoosePokemon: ->(*) { $game_variables = [nil, choice] },
            pbStorePokemon: ->(pkmn) { @stored.push(pkmn) },
        }
        stubs.reduce(proc { battle.pbRecordAndStoreCaughtPokemon }) { |inner, (name, value)| proc { battle.stub(name, value, &inner) } }.call
        battle
    end

    def test_a_catch_can_be_nicknamed_and_goes_to_the_pc_beside_a_party_with_room
        fill_party(2)
        store_catch(nickname: true)

        assert_equal ["Spot", [@caught]], [@caught.name, @stored]
    end

    def test_with_a_full_party_a_catch_goes_to_the_pc_if_not_wanted_in_it
        fill_party
        store_catch(add: false)

        assert_equal [[@caught], false], [@stored, $Trainer.party.include?(@caught)]
    end

    def test_cancelling_the_choice_of_whom_to_send_back_sends_the_catch_instead
        fill_party
        store_catch(choice: -1)

        assert_equal [[@caught], false], [@stored, $Trainer.party.include?(@caught)]
    end

    def test_the_party_member_sent_back_leaves_the_battle_and_the_catch_takes_its_place
        sentBack = fill_party[1]
        battle = store_catch(choice: 1)

        assert_equal [[sentBack], @caught], [@stored, $Trainer.party[1]]
        assert_equal [[sentBack, true, true]], battle.peer.left
    end

    # The catch's items become those the slot's member is given back after battle.
    def test_the_party_member_sent_back_has_its_items_from_before_the_battle
        sentBack = fill_party[1]
        battle = store_catch(choice: 1)

        assert_equal [[:ORANBERRY], []], [sentBack.items, battle.initialItems[0][1]]
    end

    def test_sending_back_an_active_battler_triggers_its_switch_out_abilities
        active = TestBattler.new(index: 0, pokemon: fill_party[1])
        triggered = []
        active.stub(:eachActiveAbility, ->(*, &block) { block.call(:RUNAWAY) }) do
            BattleHandlers.stub(:triggerAbilityOnSwitchOut, ->(ability, battler, _battle, endBattle) { triggered.push([ability, battler, endBattle]) }) do
                store_catch(choice: 1, battlers: [TestBattler.new(index: 1), active])
            end
        end

        assert_equal [[:RUNAWAY, active, true]], triggered
    end
end
