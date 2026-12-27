require_relative "../../../../support/test_helper"

class AbilitiesOnSwitchInTest < Minitest::Test
    # A TestBattler that knows attacks of attacking_types, is the player's or not as given, and
    # records the arguments of each pbInitialize call.
    class SwitchInBattler < TestBattler
        attr_reader :initialized_with

        def initialize(attacking_types: [], player: false, **keywords)
            super(**keywords)
            @attacking_types = attacking_types
            @player = player
            @initialized_with = []
        end

        def pbHasAttackingType?(type) = @attacking_types.include?(type)
        def pbOwnedByPlayer? = @player

        def pbInitialize(pokemon, partyIndex)
            @initialized_with << [pokemon, partyIndex]
        end
    end

    # A TestBattle that records each forced move, answering it with a score of 40.
    class SwitchInBattle < TestBattle
        attr_reader :forced_moves, :scene, :sides, :autoTesting

        def initialize(scene: nil, sides: [], **keywords)
            super(**keywords)
            @scene = scene
            @sides = sides
            @autoTesting = false
            @forced_moves = []
        end

        def forceUseMove(user, move, **options)
            @forced_moves << [user, move, options]
            40
        end
    end

    def trigger(ability, battler, battle, aiCheck: false)
        BattleHandlers.triggerAbilityOnSwitchIn(ability, battler, battle, aiCheck)
    end

    # WAVEBRINGER

    # A SwitchInBattle of one battler a side, whose foe's position has the effects given. Records
    # each forced move's target too.
    class WavebringerBattle < SwitchInBattle
        Position = Struct.new(:effects) do
            def effectActive?(effect) = effects.include?(effect)
        end

        attr_reader :battlers, :positions

        def initialize(foe_position_effects: [])
            super()
            @battlers = [SwitchInBattler.new(battle: self), SwitchInBattler.new(battle: self, index: 1)]
            @positions = [Position.new([]), Position.new(foe_position_effects)]
        end

        def pbGetOpposingIndicesInOrder(idxBattler) = [idxBattler ^ 1]

        def forceUseMove(user, move, target, **options)
            @forced_moves << [user, move, target, options]
            40
        end
    end

    def test_wavebringer_uses_tsunami_on_the_foe_opposite
        battle = WavebringerBattle.new
        kyogre = battle.battlers[0]
        trigger(:WAVEBRINGER, kyogre, battle)

        assert_equal [[kyogre, :TSUNAMI, 1, { ability: :WAVEBRINGER, aiCheck: false }]], battle.forced_moves
    end

    def test_wavebringer_scores_as_tsunami_for_the_ai
        battle = WavebringerBattle.new
        kyogre = battle.battlers[0]

        assert_equal 40, trigger(:WAVEBRINGER, kyogre, battle, aiCheck: true)
        assert_equal [[kyogre, :TSUNAMI, 1, { ability: :WAVEBRINGER, aiCheck: true }]], battle.forced_moves
    end

    def test_wavebringer_does_nothing_while_a_foretold_move_awaits_the_foe
        battle = WavebringerBattle.new(foe_position_effects: [:ForetoldMoveCounter])
        trigger(:WAVEBRINGER, battle.battlers[0], battle)

        assert_empty battle.forced_moves
    end

    # PRIMEVALIMPOSTER

    PartyMember = Struct.new(:ev, :fainted) do
        attr_reader :stats_calculated

        def fainted? = fainted

        def calc_stats
            @stats_calculated = true
        end
    end

    # A TestBattle holding the opposing side's party and its order, which records the calls that
    # rebuild that side.
    class ImposterBattle < TestBattle
        attr_accessor :bossBattle, :opponent
        attr_reader :party, :party_order, :rebuilds

        def initialize(**)
            super
            @bossBattle = true
            @party = [:avatar]
            @party_order = [0]
            @rebuilds = []
        end

        def pbParty(_idxBattler) = @party
        def pbPartyOrder(_idxBattler) = @party_order
        def addBattlerSlot(*args) = @rebuilds.push([:add_slot, *args])
        def remakeDataBoxes = @rebuilds.push([:data_boxes])
        def remakeBattleSpritesOnSide(side) = @rebuilds.push([:sprites, side])
    end

    # Triggers Primeval Imposter against a player with the party given.
    def become_imposter(party)
        battle = ImposterBattle.new
        battler = SwitchInBattler.new(index: 1, boss: true, battle: battle)
        clone = Struct.new(:party).new(party)
        NPCTrainer.stub(:cloneFromPlayer, clone) { trigger(:PRIMEVALIMPOSTER, battler, battle) }
        [battle, battler, clone]
    end

    def party_member(fainted: false)
        PartyMember.new({ ATTACK: 5, SPEED: 0 }, fainted)
    end

    def test_primeval_imposter_orders_its_new_party_by_index
        battle, = become_imposter([party_member, party_member, party_member])

        assert_equal [0, 1, 2], battle.party_order
    end

    def test_primeval_imposter_takes_the_players_unfainted_pokemon_with_boosted_stats
        healthy = party_member
        battle, = become_imposter([party_member(fainted: true), nil, healthy])

        assert_equal [healthy], battle.party
        assert_equal({ ATTACK: 15, SPEED: 10 }, healthy.ev)
        assert healthy.stats_calculated
    end

    def test_primeval_imposter_turns_the_boss_battle_into_a_trainer_battle
        battle, battler, clone = become_imposter([party_member])

        assert_attributes({ bossBattle: false, opponent: [clone] }, battle)
        refute_predicate battler, :boss?
    end

    def test_primeval_imposter_sends_out_a_second_pokemon_when_there_is_one
        first = party_member
        second = party_member
        battle, battler = become_imposter([first, second])

        assert_equal [[first, 0]], battler.initialized_with
        assert_equal [[:add_slot, second, 1, 0]], battle.rebuilds
    end

    def test_primeval_imposter_with_one_pokemon_remakes_its_side
        battle, = become_imposter([party_member])

        assert_equal [[:data_boxes], [:sprites, 1]], battle.rebuilds
    end

    # FALSEFRONT

    # A scene whose player always picks the choice at the index given, recording the choices shown.
    class ChoiceScene
        attr_reader :choices

        def initialize(pick)
            @pick = pick
        end

        def pbChooseWithThinkingLoop(_message, choices)
            @choices = choices
            @pick
        end
    end

    # The effects False Front applies to a battler given these keywords.
    def false_front(scene: nil, **battler)
        %i[FIGHTING DARK FAIRY].each { |type| create_type(id: type) }
        battle = SwitchInBattle.new(scene: scene)
        holder = SwitchInBattler.new(battle: battle, **battler)
        trigger(:FALSEFRONT, holder, battle)
        holder.applied_effects
    end

    def test_false_front_lets_the_player_choose_a_type_by_name
        scene = ChoiceScene.new(1)

        assert_equal [[:Type3, :DARK]], false_front(scene: scene, player: true)
        assert_equal %w[Fighting Dark Fairy], scene.choices
    end

    def test_false_front_gives_a_trainers_pokemon_a_type_it_attacks_with
        assert_equal [[:Type3, :FAIRY]], false_front(attacking_types: [:FAIRY])
    end

    def test_false_front_gives_a_trainers_pokemon_fighting_when_it_attacks_with_none_of_them
        assert_equal [[:Type3, :FIGHTING]], false_front
    end

    # SCREENCLEANER

    # A side of the field with the active effects given, by id.
    Side = Struct.new(:index, :effects) do
        def eachEffect(_onlyActive = false)
            effects.to_a.each { |id, value| yield id, value, GameData::BattleEffect.get(id) }
        end

        def disableEffect(effect)
            effects.delete(effect)
        end
    end

    # A battle with a five-turn screen on the side at index screen_side, and Screen Cleaner's
    # holder at index 0.
    def screen_battle(screen_side)
        GameData::BattleEffect.register_effect(:Side, { id: :TestScreen, real_name: "Test Screen", type: :Integer, is_screen: true })
        sides = [Side.new(0, {}), Side.new(1, {})]
        sides[screen_side].effects[:TestScreen] = 5
        battle = SwitchInBattle.new(sides: sides)
        [battle, SwitchInBattler.new(index: 0, battle: battle)]
    end

    def test_screen_cleaner_scores_a_foes_screen_by_its_turns_left
        battle, holder = screen_battle(1)

        assert_equal 70, trigger(:SCREENCLEANER, holder, battle, aiCheck: true)
    end

    def test_screen_cleaner_scores_its_own_sides_screen_against_itself
        battle, holder = screen_battle(0)

        assert_equal(-70, trigger(:SCREENCLEANER, holder, battle, aiCheck: true))
    end

    def test_screen_cleaner_removes_screens_from_both_sides
        battle, holder = screen_battle(0)
        battle.sides[1].effects[:TestScreen] = 2
        trigger(:SCREENCLEANER, holder, battle)

        assert_equal [{}, {}], battle.sides.map(&:effects)
    end
end
