require_relative "../../../support/test_helper"

# INVESTIGATOR's alert, live and in a replay, the replay's command phase, and auto-testing's picks.
class BattlePhaseCommandTest < Minitest::Test
    # A TestBattler whose foes are those given.
    class AlertBattler < TestBattler
        attr_accessor :foes, :getMoves

        def eachOpposing(&) = (@foes || []).each(&)
        def opposes?(i = 0) = (@index & 1) != ((i.respond_to?(:index) ? i.index : i) & 1)
    end

    TestMove = Struct.new(:status) do
        def statusMove? = status
    end

    # Samples the last foe, recording messages, rolls and runs in order in events.
    class AlertBattle < PokeBattle_Battle
        attr_reader :battlers, :events

        def initialize(battlers, choices) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @battlers = battlers
            @choices = choices
            @events = []
            @decision = 0
        end

        def pbRandomSample(array)
            @events.push([:sample, array.map(&:index)])
            array.last
        end

        def pbShowAbilitySplash(*); end
        def pbHideAbilitySplash(*); end
        def pbDisplay(message) = @events.push([:display, message])
        def pbDisplayBossNarration(message) = @events.push([:narration, message])
        def pbRun(index) = @events.push([:run, index])
        def pbCommandPhaseLoop(_isPlayer); end
        def maxBattlerIndex = @battlers.length - 1
    end

    class Scene
        def pbBeginCommandPhase; end
    end

    # The replayer's own command phase over those battlers, without opening a recording.
    # loop_saw holds each battler's choice when the foes' command loop starts.
    class ReplayBattle < AlertBattle
        include PokeBattle_BattleReplayer

        attr_reader :loop_saw

        def initialize(battlers, recorded, choices: battlers.map { [:None, 0, nil, -1] }, ambush: nil) # rubocop:disable Lint/MissingSuper -- skips the replayer's initialize, which opens a recording
            @battlers = battlers
            @playerAmbushing = ambush == :player
            @foeAmbushing = ambush == :foe
            @choices = choices
            @events = []
            @decision = 0
            @turnCount = 0
            @commandPhasesThisRound = 0
            @scene = Scene.new
            @megaEvolution = [[-1, -1], [-1, -1]]
            @decision_sync = BattleDecisionSync::LogSourceBackend.new(
                battle: self, recorded_choices: [recorded.map { |choice| [choice] }], recorded_switches: {}, recorded_options: {}
            )
        end

        def pbCommandPhaseLoop(_isPlayer) = @loop_saw = @choices.map(&:first)

        def pbRandomSample(array)
            @events.push([:sample, array.map(&:index)])
            array.last
        end
    end

    # Holds the extra moves an ambush takes away.
    FakePokemon = Struct.new(:extraMovesPerTurn)

    def battlers(abilities: [:INVESTIGATOR])
        user = AlertBattler.new(index: 0, name: "Sleuth", abilities: abilities, pokemon: FakePokemon.new(1))
        left = AlertBattler.new(index: 1, name: "Left", pokemon: FakePokemon.new(1))
        right = AlertBattler.new(index: 3, name: "Right", pokemon: FakePokemon.new(1))
        ally = AlertBattler.new(index: 2, name: "Ally", fainted: true)
        user.foes = [left, right]
        [left, right].each { |foe| foe.getMoves = [TestMove.new(false), TestMove.new(true)] }
        user.getMoves = [TestMove.new(false)]
        [user, left, ally, right]
    end

    ROLL = [:sample, [1, 3]].freeze

    def test_an_investigator_reads_the_choice_of_a_random_foe
        battle = AlertBattle.new(battlers, [[], [:SwitchOut, 1, nil], [], [:UseMove, 1, TestMove.new(true), 0]])
        battle.investigatorAlerts

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will use a status move!"]], battle.events
    end

    def test_no_investigator_takes_no_roll
        battle = AlertBattle.new(battlers(abilities: []), [[], [:None], [], [:None]])
        battle.investigatorAlerts

        assert_empty battle.events
    end

    def test_a_replay_reads_the_recorded_choice_with_the_same_roll
        battle = ReplayBattle.new(battlers, [[:UseMove, 0, nil, 1], [:UseMove, 0, nil, 0], [], [:UseMove, 0, nil, 0]])
        battle.pbCommandPhase

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will use an attack!"]], battle.events
    end

    # The player runs after the alert, as in the battle recorded.
    def test_a_replay_takes_the_roll_before_the_player_runs
        battle = ReplayBattle.new(battlers, [[:None, 0, nil, -1], [:UseMove, 0, nil, 0], [], [:SwitchOut, 1, nil]])
        battle.pbCommandPhase

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will switch out!"], [:run, 0]], battle.events
    end

    # A choice left over from last turn would make the loop skip that battler, so its AI
    # hooks (an avatar's extra moves and target rolls) wouldn't run. The fainted ally
    # can't choose, so it keeps its own.
    def test_a_replay_clears_last_turns_choices_before_the_foes_choose
        stale = [[:UseMove, 0, nil, 1], [:UseMove, 0, nil, 0], [:SwitchOut, 1, nil], [:UseMove, 0, nil, 0]]
        battle = ReplayBattle.new(battlers, [[:UseMove, 0, nil, 1], [:UseMove, 0, nil, 0], [], [:UseMove, 0, nil, 0]], choices: stale)
        battle.pbCommandPhase

        assert_equal %i[None None SwitchOut None], battle.loop_saw
    end

    def test_a_replays_extra_command_phase_clears_last_phases_choices
        stale = [[:UseMove, 0, nil, 1], [:UseMove, 0, nil, 0], [:SwitchOut, 1, nil], [:UseMove, 0, nil, 0]]
        battle = ReplayBattle.new(battlers, stale, choices: stale)
        battle.pbExtraCommandPhase

        assert_equal %i[None None SwitchOut None], battle.loop_saw
    end

    # Cut off before the phase's choices were recorded: the foes' AI mustn't choose instead.
    def test_a_replay_ends_at_a_command_phase_with_no_recorded_choices
        %i[pbCommandPhase pbExtraCommandPhase].each do |phase|
            battle = ReplayBattle.new(battlers, [nil, nil, nil, nil])

            assert_raises(PokeBattle_BattleReplayer::RecordingEndedError) { battle.public_send(phase) }
            assert_nil battle.loop_saw
        end
    end

    # The extra moves per turn of the player's battler and each foe, the fainted ally skipped.
    def extra_moves(battle) = [0, 1, 3].map { |i| battle.battlers[i].pokemon.extraMovesPerTurn }

    # The ambushed foes' choices were recorded as :None; running them would make a wild foe flee.
    def test_a_replayed_player_ambush_skips_the_foes_turn_without_running_them
        recorded = [[:UseMove, 0, nil, 1], [:None, 0, nil, -1], [], [:None, 0, nil, -1]]
        battle = ReplayBattle.new(battlers(abilities: []), recorded, ambush: :player)
        battle.pbCommandPhase

        assert_equal [[:narration, "Your foe was <imp>ambushed</imp>! You get a free turn!"]], battle.events
        assert_nil battle.loop_saw
        assert_equal [1, 0, 0], extra_moves(battle)
    end

    # The ambushed player's choices were recorded as :None; running them would forfeit.
    def test_a_replayed_foe_ambush_doesnt_make_the_player_forfeit
        recorded = [[:None, 0, nil, -1], [:UseMove, 0, nil, 0], [], [:UseMove, 0, nil, 0]]
        battle = ReplayBattle.new(battlers(abilities: []), recorded, ambush: :foe)
        battle.pbCommandPhase

        assert_equal [[:narration, "You were <imp>ambushed</imp>! The foe gets a free turn!"]], battle.events
        assert_equal [0, 1, 1], extra_moves(battle)
    end

    # A live battle's command phase, recording each side's turn to choose and the choice dialogue.
    class LiveBattle < AlertBattle
        def initialize(battlers, choices, ambush: nil, turn: 0, foe_choice: nil)
            super(battlers, choices)
            @playerAmbushing = ambush == :player
            @foeAmbushing = ambush == :foe
            @turnCount = turn
            @foe_choice = foe_choice
            @scene = Scene.new
            @megaEvolution = [[-1, -1], [-1, -1]]
        end

        # The foes' turn gives the last foe foe_choice.
        def pbCommandPhaseLoop(isPlayer)
            @events.push([:choose, isPlayer ? :player : :foes])
            @choices[3] = @foe_choice if !isPlayer && @foe_choice
        end

        def triggerBattlerChoiceDialogue(battler, _choice) = @events.push([:dialogue, battler.index])
    end

    def live_battle(**keywords) = LiveBattle.new(battlers, Array.new(4) { [:None, 0, nil, -1] }, **keywords)

    def test_a_live_phase_reads_the_foes_choice_before_the_player_chooses
        battle = live_battle(foe_choice: [:SwitchOut, 1, nil])
        battle.pbCommandPhase
        expected = [[:choose, :foes], ROLL, [:display, "Sleuth predicts that Right will switch out!"], [:choose, :player],
                    [:dialogue, 0], [:dialogue, 1], [:dialogue, 2], [:dialogue, 3]]

        assert_equal expected, battle.events
    end

    def test_a_live_ambush_skips_the_ambushed_sides_turn_to_choose
        turns = %i[player foe].map do |ambush|
            battle = live_battle(ambush: ambush)
            battle.pbCommandPhase
            battle.events.select { |event| event[0] == :choose }
        end

        assert_equal [[[:choose, :player]], [[:choose, :foes]]], turns
    end

    # Each side is ambushed only on turn 0, and only by the other.
    def test_only_the_ambushed_side_loses_its_choice_and_only_on_turn_0
        ambushed = [0, 1].map do |turn|
            battle = live_battle(ambush: :foe, turn: turn)
            [0, 1].map { |index| battle.ambushedThisTurn?(index) }
        end

        assert_equal [[true, false], [false, false]], ambushed
    end

    def test_a_live_extra_phase_lets_the_foes_choose_then_the_player
        battle = live_battle
        battle.pbExtraCommandPhase

        assert_equal [[:choose, :foes], [:choose, :player]], battle.events
    end

    # A fainted foe can't be read; with none left, nothing is rolled.
    def test_an_investigator_reads_only_living_foes
        events = [false, true].map do |rightFainted|
            sleuth = AlertBattler.new(index: 0, name: "Sleuth", abilities: [:INVESTIGATOR])
            left = AlertBattler.new(index: 1, fainted: true)
            ally = AlertBattler.new(index: 2)
            right = AlertBattler.new(index: 3, fainted: rightFainted)
            sleuth.foes = [left, right]
            battle = AlertBattle.new([sleuth, left, ally, right], [[], [:None], [], [:None]])
            battle.investigatorAlerts
            battle.events
        end

        assert_equal [[[:sample, [3]]], []], events
    end

    # The AI's calls, in order.
    class LoopAI
        attr_reader :log

        def initialize = @log = []
        def resetPrecalculations = @log.push(:reset)
        def pbEnemyCommandChosen(index) = @log.push([:chosen, index])
        def pbDefaultChooseEnemyCommand(index) = @log.push([:default, index])
        def pbChooseMovesBoss(index) = @log.push([:boss, index])
        def pbEvaluateMoveTrainer(user, move) = @log.push([:evaluate, user.index, move.id])
    end

    # The real command loop over the given battlers, with each foe's choice read from recorded.
    class LoopBattle < PokeBattle_Battle
        attr_reader :battlers, :choices, :battleAI

        def initialize(battlers, recorded) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @battlers = battlers
            @choices = battlers.map { [:None, 0, nil, -1] }
            @decision = 0
            @turnCount = 0
            @commandPhasesThisRound = 0
            @battleAI = LoopAI.new
            @decision_sync = BattleDecisionSync::LogSourceBackend.new(
                battle: self, recorded_choices: [recorded.map { |choice| [choice] }], recorded_switches: {}, recorded_options: {}
            )
        end

        def pbOwnedByPlayer?(idxBattler) = !opposes?(idxBattler)
    end

    def loop_battlers(boss: false) = (0..3).map { |i| AlertBattler.new(index: i, boss: boss, pokemon: FakePokemon.new(0), effects: { ExtraTurns: 0 }) }

    # A Cable Club peer's choice arrives through the same source as a replayed one.
    def test_a_foes_recorded_choice_replaces_the_ais
        battle = LoopBattle.new(loop_battlers, [nil, [:SwitchOut, 1, nil], nil, nil])
        battle.pbCommandPhaseLoop(false)

        assert_equal [[:SwitchOut, 1, nil], [:None, 0, nil, -1]], battle.choices.values_at(1, 3)
        assert_equal [:reset, [:chosen, 1], [:default, 3]], battle.battleAI.log
    end

    def test_an_auto_tested_boss_chooses_as_a_boss_then_has_its_choices_side_effects
        battle = LoopBattle.new(loop_battlers(boss: true), [])
        battle.chooseAutoTesting(1)

        assert_equal [[:boss, 1], [:chosen, 1]], battle.battleAI.log
    end

    def test_an_auto_tested_trainer_uses_a_random_move_still_in_the_game
        create_type(id: :NORMAL)
        create_move(id: :OLDMOVE, cut: true)
        create_move(id: :ZMOVE, zmove: true)
        create_move(id: :TACKLE, total_pp: 35)
        battlers = loop_battlers.each { |b| b.getMoves = [] }
        battle = LoopBattle.new(battlers, [])
        battle.chooseAutoTesting(1)
        choice = battle.choices[1]

        assert_equal [:UseMove, 0, :TACKLE, -1, :TACKLE], [*choice.values_at(0, 1), choice[2].id, choice[3], battlers[1].getMoves[0].id]
        assert_equal [[:evaluate, 1, :TACKLE]], battle.battleAI.log
    end

    def test_an_auto_tested_held_item_is_one_that_can_be_held_other_than_a_mega_stone
        create_item(id: :POTION, pocket: 2)
        create_item(id: :VENUSAURITE, pocket: 5, flags: ["MegaStone"])
        create_item(id: :LEFTOVERS, pocket: 5)

        assert_equal :LEFTOVERS, LoopBattle.new(loop_battlers, []).getRandomHeldItem
    end
end

# Auto-testing's changes to the parties of a battle built for real, before any battler is out.
class AutoTestingChangesTest < Minitest::Test
    include RulesHelpers

    PokemonTemp = Struct.new(:regionalDexes)

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :Genderless)
        create_item(id: :LEFTOVERS, pocket: 5)
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = [make_pokemon(:EEVEE, level: 20)]
        @opponent = NPCTrainer.new("Blue", :RIVAL)
        @opponent.party = [make_pokemon(:EEVEE, level: 20)]
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    # Notes each Pokémon it's told a battler changed to.
    class Scene
        attr_reader :changed

        def initialize = @changed = []
        def pbChangePokemon(index, pokemon) = @changed.push([index, pokemon])
    end

    def battle(boss:)
        battle = PokeBattle_Battle.new(Scene.new, $Trainer.party, @opponent.party, $Trainer, @opponent)
        battle.bossBattle = boss
        battle
    end

    def held_items = [$Trainer.party, @opponent.party].map { |party| party[0].items }

    # The player's Pokémon is out, so it changes as a battler instead, keeping its items.
    def test_a_party_member_out_of_battle_gets_a_random_held_item
        battle = battle(boss: false)
        battler = PokeBattle_Battler.new(battle, 0)
        battler.pbInitialize($Trainer.party[0], 0)
        battle.battlers[0] = battler
        battle.changesForAutoTesting

        assert_equal [[], [:LEFTOVERS]], held_items
        assert_equal [[0, $Trainer.party[0]]], battle.scene.changed
    end

    def test_a_boss_battle_keeps_its_parties
        battle(boss: true).changesForAutoTesting

        assert_equal [[], []], held_items
    end
end
