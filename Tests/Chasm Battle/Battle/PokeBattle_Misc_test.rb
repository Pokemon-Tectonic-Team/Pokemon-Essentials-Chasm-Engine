require_relative "../../support/test_helper"

# pbChooseTriggeredOption: the pick an ability has a battler's owner make outside a move's use.
class PokeBattleMiscTest < Minitest::Test
    # Answers prompts with the index given, counting them, and its samples are the last element.
    class OptionBattle < PokeBattle_Battle
        attr_reader :prompts

        def initialize(decision_sync, prompt_answer: 0, auto_testing: false) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @decision_sync = decision_sync
            @prompt_answer = prompt_answer
            @autoTesting = auto_testing
            @scene = self
            @prompts = 0
        end

        def pbRandomSample(array) = array.last

        def pbChooseWithThinkingLoop(_prompt, _names)
            @prompts += 1
            @prompt_answer
        end

        def choose(battler, options = %i[a b c], ai_default_index: nil)
            pbChooseTriggeredOption(battler, options, options.map(&:to_s), "Which?", ai_default_index: ai_default_index)
        end
    end

    Chooser = Struct.new(:index, :owned) do
        def pbOwnedByPlayer? = owned
    end

    PLAYERS = Chooser.new(0, true)
    FOES = Chooser.new(1, false)

    def live = BattleDecisionSync::LiveBackend.new

    def sink(options)
        BattleDecisionSync::LogSinkBackend.new(recorded_choices: [], recorded_switches: {}, recorded_options: options)
    end

    def source(options, battle: nil)
        BattleDecisionSync::LogSourceBackend.new(battle: battle, recorded_choices: [], recorded_switches: {}, recorded_options: options)
    end

    def test_the_player_picks_through_a_prompt
        battle = OptionBattle.new(live, prompt_answer: 1)

        assert_equal [:b, 1], [battle.choose(PLAYERS), battle.prompts]
    end

    def test_the_ai_picks_through_the_battles_rolls
        battle = OptionBattle.new(live)

        assert_equal [:c, 0], [battle.choose(FOES), battle.prompts]
    end

    def test_the_ai_takes_its_default_without_a_roll
        battle = OptionBattle.new(live)

        assert_equal [:b, 0], [battle.choose(FOES, ai_default_index: 1), battle.prompts]
    end

    def test_auto_testing_rolls_despite_an_ai_default
        battle = OptionBattle.new(live, auto_testing: true)

        assert_equal :c, battle.choose(FOES, ai_default_index: 1)
    end

    def test_auto_testing_picks_for_the_player
        battle = OptionBattle.new(live, auto_testing: true)

        assert_equal [:c, 0], [battle.choose(PLAYERS), battle.prompts]
    end

    def test_a_single_option_takes_no_pick
        battle = OptionBattle.new(live)

        assert_equal [:only, 0], [battle.choose(PLAYERS, [:only]), battle.prompts]
    end

    def test_an_ordinary_battle_runs_unsynced_work_as_it_is
        assert_equal(:ran, OptionBattle.new(live).pbWithoutSyncedRandom { :ran })
    end

    def test_the_players_pick_is_recorded_and_replays_without_a_prompt
        options = {}
        OptionBattle.new(sink(options), prompt_answer: 1).choose(PLAYERS)
        replay = OptionBattle.new(source(options))

        assert_equal [:b, 0], [replay.choose(PLAYERS), replay.prompts]
    end

    # An online peer's pick is recorded, and replays without the roll an AI's pick takes.
    def test_a_peers_recorded_pick_replays_without_a_roll
        replay = OptionBattle.new(source({ 1 => [1] }))

        assert_equal [:b, 0], [replay.choose(FOES), replay.prompts]
    end

    # The AI's pick is rolled again on replay, from the battle's rolls.
    def test_the_ais_pick_is_not_recorded
        options = {}
        OptionBattle.new(sink(options)).choose(FOES)

        assert_empty options
    end

    # Gives the answers in order to yes/no prompts, and counts them.
    class ConfirmBattle < PokeBattle_Battle
        attr_reader :prompts

        def initialize(decision_sync, answers = []) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @decision_sync = decision_sync
            @answers = answers
            @prompts = 0
        end

        def pbDisplayConfirm(_msg)
            @prompts += 1
            @answers.shift
        end

        def confirm(times) = Array.new(times) { pbRecordedConfirm("Sure?") }
    end

    def test_yes_and_no_answers_replay_in_order_without_a_prompt
        options = {}
        ConfirmBattle.new(sink(options), [false, true]).confirm(2)
        replay = ConfirmBattle.new(source(options))

        assert_equal [[false, true], 0], [replay.confirm(2), replay.prompts]
    end

    # Auto testing shows no prompt, which answers nil.
    def test_an_unshown_prompt_is_recorded_as_a_no
        options = {}
        ConfirmBattle.new(sink(options), [nil]).confirm(1)

        assert_equal({ :confirm => [false] }, options)
    end

    # As when an NPC partner has Empathfinder.
    def test_a_recorded_answer_is_not_taken_as_a_battlers_option
        options = {}
        ConfirmBattle.new(sink(options), [true]).confirm(1)
        partner = Chooser.new(2, false)
        offline = Struct.new(:is_online?).new(false)

        assert_equal :c, OptionBattle.new(source(options, battle: offline)).choose(partner)
    end
end

# What a battle records of a Pokémon disguised by Illusion as the last of its team, for the AI
# and for the Poké X-Ray's notes online.
class IllusionRevealsTest < Minitest::Test
    include RulesHelpers

    PokemonTemp = Struct.new(:regionalDexes)

    class RevealBattle < PokeBattle_Battle
        attr_writer :online

        def is_online? = @online
        def pbDisplay(_message); end
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_ability(id: :ILLUSION)
        create_item(id: :LEFTOVERS)
        create_move(id: :TACKLE)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :Genderless)
        # Two abilities, so having Illusion isn't known from its species.
        create_species(id: :ZORUA, abilities: %i[ILLUSION RUNAWAY], happiness: 0, gender_ratio: :Genderless)
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = team
        @opponent = NPCTrainer.new("Blue", :RIVAL)
        @opponent.party = team
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def team
        zorua = make_pokemon(:ZORUA)
        zorua.ability_index = 0
        [zorua, make_pokemon(:EEVEE)]
    end

    # The disguised Pokémon at the battler index, just sent out.
    def disguised(battler_index, online:)
        @battle = RevealBattle.new(nil, $Trainer.party, @opponent.party, $Trainer, @opponent)
        @battle.online = online
        @battle.internalBattle = false
        battler = @battle.battlers[battler_index] = PokeBattle_Battler.new(@battle, battler_index)
        battler.pbInitialize(@battle.pbParty(battler_index)[0], 0)
        @battle.pbSetSeen(battler)
        battler
    end

    def reveal_all(battler)
        battler.aiSeesMove(:TACKLE)
        battler.aiLearnsItem(:LEFTOVERS)
        battler.aiLearnsAbility(:ILLUSION)
    end

    def known(pokemon) = [@battle.aiKnownMoves(pokemon), @battle.aiKnownItems(pokemon), @battle.aiKnownAbilities(pokemon)]

    def shown = @opponent.party.map { |pokemon| @battle.pokemonShown?(pokemon) }

    def test_online_a_disguised_pokemon_shows_only_its_disguise
        disguised(1, online: true)

        assert_equal [false, true], shown
    end

    # The disguise can't do what the disguised Pokémon does, and noting it on either tells them apart.
    def test_online_nothing_a_disguised_pokemon_reveals_is_noted
        reveal_all(disguised(1, online: true))

        zorua, eevee = @opponent.party

        assert_equal [[[], [], []], [[], [], [:RUNAWAY]]], [known(zorua), known(eevee)]
    end

    def test_online_reveals_are_noted_once_the_illusion_ends
        battler = disguised(1, online: true)
        battler.disableEffect(:Illusion)
        @battle.pbSetSeen(battler)
        reveal_all(battler)

        assert_equal [true, true], shown
        assert_equal [[:TACKLE], [:LEFTOVERS], [:ILLUSION]], known(@opponent.party[0])
    end

    # The message that it fainted uses its own name.
    def test_a_fainted_pokemon_is_shown_as_itself
        battler = disguised(1, online: true)
        battler.hp = 0
        @battle.pbMarkShown(battler)

        assert_equal [true, true], shown
    end

    def test_seeing_an_empty_position_shows_nobody
        disguised(1, online: true)
        @battle.pbSetSeen(nil)

        assert_equal [false, true], shown
    end

    def test_a_disguised_pokemon_is_registered_in_the_pokedex_as_its_disguise
        battler = disguised(1, online: false)
        @battle.internalBattle = true
        @battle.pbSetSeen(battler)

        assert_equal([false, true], %i[ZORUA EEVEE].map { |species| $Trainer.pokedex.seen?(species) })
    end

    # pbShowAbilitySplash's note for a Pokémon that isn't a battler.
    def test_an_opponent_s_shown_ability_is_noted_only_online
        noted = [[0, false], [1, false], [1, true]].map do |side, online|
            disguised(1, online: online)
            zorua = @battle.pbParty(side)[0]
            @battle.aiLearnsPokemonAbility(zorua, side, :ILLUSION)
            @battle.aiKnownAbilities(zorua)
        end

        assert_equal [[:ILLUSION], [], [:ILLUSION]], noted
    end

    def test_a_pokemon_new_to_the_battle_starts_with_only_what_its_species_gives_away
        disguised(1, online: true)
        newcomer = make_pokemon(:EEVEE)

        assert_equal [[:RUNAWAY], []], [@battle.aiKnownAbilities(newcomer), @battle.aiKnownItems(newcomer)]
    end

    # The AI ignores the moves until it learns of the Illusion.
    def test_offline_the_ai_still_records_what_a_disguised_pokemon_reveals
        battler = disguised(0, online: false)
        fooled = battler.hiddenByIllusion?
        reveal_all(battler)

        assert_equal [true, false], [fooled, battler.hiddenByIllusion?]
        assert_equal [[:TACKLE], [:LEFTOVERS], [:ILLUSION]], known($Trainer.party[0])
    end
end
