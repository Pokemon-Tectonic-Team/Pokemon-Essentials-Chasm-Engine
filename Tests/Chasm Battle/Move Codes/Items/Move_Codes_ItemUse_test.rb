require_relative "../../../support/test_helper"

class ItemUseMoveCodesTest < Minitest::Test
    # A TestBattle that also answers the prompts, animations and battle facts the item moves read.
    # pbDisplayPaused and pbDisplayBrief record into messages too; the scene picks choice_index.
    # Choices go through the live (unrecorded, offline) decision backend, as in an ordinary battle.
    class ItemBattle < TestBattle
        attr_reader :animations, :thrown_in, :decision_sync
        attr_accessor :autoTesting

        Scene = Struct.new(:choice_index, :prompts) do
            def pbChooseWithThinkingLoop(prompt, options)
                prompts.push([prompt, options])
                choice_index
            end
        end

        def initialize(wild: false, choice_index: 0, **keywords)
            super(**keywords)
            @wild = wild
            @scene = Scene.new(choice_index, [])
            @autoTesting = false
            @decision_sync = BattleDecisionSync::LiveBackend.new
            @animations = []
            @thrown_in = []
        end

        attr_reader :scene

        def wildBattle? = @wild
        def pbDisplayPaused(msg, no_highlighting: false) = pbDisplay([:paused, msg, no_highlighting].compact.first(2))
        def pbDisplayBrief(msg) = pbDisplay(msg)
        def triggerThrownIn(user) = @thrown_in.push(user)

        def pbCommonAnimation(name, user = nil, _targets = nil)
            @animations.push([name, user])
        end

        def pbAnimation(id, user, _targets, _hitNum = 0)
            @animations.push([id, user])
        end
    end

    # A TestBattler that records in log each call that acts on it, answering the battler queries
    # the item moves read from keywords.
    class ItemBattler < TestBattler
        attr_reader :log
        attr_accessor :recyclableItem

        def initialize(can_add: true, owned_by_player: false, species: :NONE, form: 0, can_status: true,
                       semi_invulnerable: false, recyclable: nil, **keywords)
            super(**keywords)
            @can_add = can_add
            @owned_by_player = owned_by_player
            @species = species
            @form = form
            @can_status = can_status
            @semi_invulnerable = semi_invulnerable
            @recyclableItem = recyclable
            @log = []
        end

        attr_reader :form

        def canAddItem?(_item = nil, _stolen = false) = @can_add
        def pbOwnedByPlayer? = @owned_by_player
        def countsAs?(speciesCheck) = @species == speciesCheck
        def semiInvulnerable? = @semi_invulnerable

        def opposes?(i = 0)
            i = i.index if i.respond_to?(:index)
            (@index & 1) != (i & 1)
        end

        def hasAnyBerry? = @items.any? { |item| GameData::Item.get(item).is_berry? }
        def hasActiveItemAI?(checkItem, ignore_fainted = false) = hasActiveItem?(checkItem, ignore_fainted)
        def eachAIKnownActiveItem(&) = eachActiveItem(&)

        def consumeItem(item, recoverable: true, belch: true) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @log.push([:consumeItem, item, belch])
            removeItem(item)
        end

        def pbHeldItemTriggerCheck(item_to_use = nil, fling = false) = @log.push([:pbHeldItemTriggerCheck, item_to_use, fling])
        def recycleItem(recyclingMsg: nil, ability: nil) = @log.push([:recycleItem]) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
        def pbChangeForm(newForm, msg) = @log.push([:pbChangeForm, newForm, msg])

        def pbRaiseMultipleStatSteps(statArray, _user, move: nil, **_options) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @log.push([:raise, statArray])
        end

        def pbLowerMultipleStatSteps(statArray, _user = nil, move: nil, **_options) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @log.push([:lower, statArray])
        end

        %i[Poison Burn Frostbite Leech Waterlog].each do |status|
            define_method(:"can#{status}?") { |_user, _showMessages, _move = nil| @can_status }
        end
        %i[Poison Burn Frostbite Leeched Waterlog].each do |status|
            define_method(:"apply#{status}") { |_user = nil, *| @log.push([:"apply#{status}"]) }
        end
    end

    def setup
        create_item(id: :LEFTOVERS, name: "Leftovers")
        create_item(id: :CHARCOAL, name: "Charcoal")
        create_item(id: :VENUSAURITE, name: "Venusaurite", flags: ["MegaStone"])
        create_item(id: :ORANBERRY, name: "Oran Berry", flags: ["Berry"])
        create_item(id: :SITRUSBERRY, name: "Sitrus Berry", flags: ["Berry"])
    end

    # A user at index 0 and a foe at 1, with the move given built over a move record of category.
    def scene_for(move_class, user: {}, target: {}, category: 2, **battle)
        user_battler = ItemBattler.new(index: 0, name: "User", **user)
        target_battler = ItemBattler.new(index: 1, name: "Target", **target)
        item_battle = ItemBattle.new(battlers: [user_battler, target_battler], **battle)
        @moves_made = (@moves_made || 0) + 1
        move = make_move(move_class, battle: item_battle, id: :"TESTMOVE#{@moves_made}", category: category, name: "Testmove")
        [move, user_battler, target_battler, item_battle]
    end

    def chosen_item(move) = move.instance_variable_get(:@chosenItem)

    # Choosing an item: GiftItem, Fling and NaturalGift each have their own copy of pbCanChooseMove?
    # and resolutionChoice, so each case runs against every move it applies to.

    # Per move: two items it can use, in order, one it can't, and the verb its prompt asks with.
    CHOOSERS = {
        PokeBattle_Move_GiftItem => [%i[CHARCOAL LEFTOVERS], :VENUSAURITE, "give away"],
        PokeBattle_Move_Fling => [%i[CHARCOAL LEFTOVERS], :VENUSAURITE, "fling"],
        PokeBattle_Move_NaturalGift => [%i[ORANBERRY SITRUSBERRY], :LEFTOVERS, "use"],
    }.freeze

    # Each way choosing fails: the move, the user's keywords and the message.
    CHOICE_FAILURES = [
        [PokeBattle_Move_GiftItem, {}, "User doesn't have an item to give away!"],
        [PokeBattle_Move_GiftItem, { items: %i[VENUSAURITE LEFTOVERS], unlosable_items: [:LEFTOVERS] }, "User can't lose any of its items!"],
        [PokeBattle_Move_Fling, {}, "User doesn't have an item to fling!"],
        [PokeBattle_Move_Fling, { items: [:LEFTOVERS], items_active: false }, "User can't use items!"],
        [PokeBattle_Move_Fling, { items: %i[VENUSAURITE LEFTOVERS], unlosable_items: [:LEFTOVERS] }, "User can't lose any of its items!"],
        [PokeBattle_Move_NaturalGift, { items: [:ORANBERRY], items_active: false }, "User can't use items!"],
        [PokeBattle_Move_NaturalGift, { items: [:LEFTOVERS] }, "User can't use any of its items!"],
        [PokeBattle_Move_NaturalGift, { items: [:ORANBERRY], unlosable_items: [:ORANBERRY] }, "User can't use any of its items!"],
    ].freeze

    # Each failure case's [result, messages] when choosing in or out of the command phase, shown or not.
    def choice_failures(command_phase:, show_message:)
        CHOICE_FAILURES.map do |move_class, user, _message|
            move, user_battler, _target, battle = scene_for(move_class, user: user)
            [move.pbCanChooseMove?(user_battler, command_phase, show_message), battle.messages]
        end
    end

    def test_a_failed_choice_in_the_command_phase_shows_a_paused_message
        expected = CHOICE_FAILURES.map { |_, _, message| [false, [[:paused, message]]] }

        assert_equal expected, choice_failures(command_phase: true, show_message: true)
    end

    def test_a_failed_choice_outside_the_command_phase_shows_a_plain_message
        expected = CHOICE_FAILURES.map { |_, _, message| [false, [message]] }

        assert_equal expected, choice_failures(command_phase: false, show_message: true)
    end

    def test_a_failed_choice_can_be_silent
        assert_equal [[false, []]] * CHOICE_FAILURES.length, choice_failures(command_phase: true, show_message: false)
    end

    def test_any_usable_item_among_unusable_ones_can_be_chosen
        results = CHOOSERS.map do |move_class, (usable, unusable, _verb)|
            move, user, = scene_for(move_class, user: { items: [unusable, usable[0]] })
            move.pbCanChooseMove?(user, false, true)
        end

        assert_equal [true] * CHOOSERS.length, results
    end

    # Each move's chosen item after resolving for a user holding items, with the battle set up by
    # the block and the replayed choice given.
    def chosen_items(items: ->(usable, unusable) { [unusable] + usable }, user: {}, replayed: nil, choice_index: 0, auto: false)
        CHOOSERS.map do |move_class, (usable, unusable, _verb)|
            move, user_battler, _target, battle = scene_for(move_class, user: { items: items.call(usable, unusable), **user },
                                                                        choice_index: choice_index)
            battle.autoTesting = auto
            move.resolutionChoice(user_battler, replayed && usable[1])
            chosen_item(move)
        end
    end

    def usable_at(index) = CHOOSERS.values.map { |usable, _, _| usable[index] }

    def test_the_only_usable_item_is_chosen
        assert_equal usable_at(0), chosen_items(items: ->(usable, unusable) { [unusable, usable[0]] })
    end

    def test_with_no_usable_item_nothing_is_chosen
        assert_equal [nil] * CHOOSERS.length, chosen_items(items: ->(_usable, unusable) { [unusable] })
    end

    def test_the_trainer_ai_chooses_its_first_usable_item
        assert_equal usable_at(0), chosen_items
    end

    def test_auto_testing_chooses_one_of_the_usable_items
        chosen = chosen_items(auto: true, user: { owned_by_player: true })
        usable = CHOOSERS.values.map(&:first)

        assert_equal([true] * CHOOSERS.length, chosen.zip(usable).map { |item, items| items.include?(item) })
    end

    def test_a_replayed_choice_is_used_for_the_player
        assert_equal usable_at(1), chosen_items(user: { owned_by_player: true }, replayed: true)
    end

    def test_the_player_is_asked_which_item_and_the_choice_is_returned
        results = CHOOSERS.map do |move_class, (usable, _unusable, _verb)|
            move, user, _target, battle = scene_for(move_class, user: { items: usable, owned_by_player: true }, choice_index: 1)
            [move.resolutionChoice(user, nil), chosen_item(move), battle.scene.prompts]
        end
        expected = CHOOSERS.values.map do |usable, _unusable, verb|
            [usable[1], usable[1], [["Which item should User #{verb}?", usable.map { |item| getItemName(item) }]]]
        end

        assert_equal expected, results
    end

    # GiftItem (Bestow)

    def bestow(user: { items: [:LEFTOVERS] }, target: {})
        move, user_battler, target_battler, battle = scene_for(PokeBattle_Move_GiftItem, user: user, target: target)
        move.resolutionChoice(user_battler, nil)
        [move, user_battler, target_battler, battle]
    end

    def test_bestow_consumes_its_item_and_ignores_substitutes
        move, user, = bestow

        assert move.consumesItem?(user)
        assert move.ignoresSubstitute?(user)
    end

    def test_bestow_fails_against_a_target_with_no_room
        move, user, target, battle = bestow(target: { can_add: false })

        assert move.pbFailsAgainstTarget?(user, target, true)
        assert_equal ["But it failed, since Target doesn't have room for a new item!"], battle.messages
    end

    def test_bestow_fails_against_a_target_that_cannot_accept_the_item
        move, user, target, battle = bestow(target: { unlosable_items: [:LEFTOVERS] })

        assert move.pbFailsAgainstTarget?(user, target, true)
        assert_equal ["But it failed, since Target can't accept an Leftovers!"], battle.messages
    end

    def test_bestow_fails_silently_when_asked_to
        move, user, target, battle = bestow(target: { can_add: false })
        move.pbFailsAgainstTarget?(user, target, false)
        target.instance_variable_set(:@can_add, true)
        target.instance_variable_set(:@unlosable_items, [:LEFTOVERS])
        move.pbFailsAgainstTarget?(user, target, false)

        assert_empty battle.messages
    end

    def test_bestow_works_against_a_target_with_room
        move, user, target, = bestow

        refute move.pbFailsAgainstTarget?(user, target, true)
    end

    def test_bestow_moves_the_item_to_the_target
        move, user, target, battle = bestow
        move.pbEffectAgainstTarget(user, target)

        assert_equal [[], [:LEFTOVERS]], [user.items, target.items]
        assert_equal ["Target received Leftovers from User!"], battle.messages
        assert_equal [[:pbHeldItemTriggerCheck, nil, false]], target.log
    end

    def test_bestow_forgets_its_item_after_use
        move, = bestow
        move.resetMoveUsageState

        assert_nil chosen_item(move)
    end

    def test_bestow_scores_giving_a_harmful_item_to_a_foe_highly
        create_item(id: :FLAMEORB)
        create_item(id: :CHOICEBAND, flags: ["ChoiceLocking"])
        results = %i[FLAMEORB CHOICEBAND].flat_map do |item|
            move, user, target, = scene_for(PokeBattle_Move_GiftItem, user: { items: [item] })
            ally = ItemBattler.new(index: 2)
            [move.getEffectScore(user, target), move.getEffectScore(user, ally)]
        end

        assert_equal [100, 0, 100, 0], results
    end

    def test_bestow_scores_giving_any_other_item_moderately
        move, user, target, = scene_for(PokeBattle_Move_GiftItem, user: { items: [:LEFTOVERS] })

        assert_equal 50, move.getEffectScore(user, target)
    end

    # Recycle

    def test_recycle_fails_with_nothing_to_recycle
        move, user, _target, battle = scene_for(PokeBattle_Move_Recycle)

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, since User doesn't have an item to recycle!"], battle.messages
    end

    def test_recycle_fails_while_holding_the_item_it_would_recycle
        move, user, _target, battle = scene_for(PokeBattle_Move_Recycle, user: { recyclable: :LEFTOVERS, items: [:LEFTOVERS] })

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, since User has the item it would recycle!"], battle.messages
    end

    def test_recycle_fails_silently_when_asked_to
        move, user, _target, battle = scene_for(PokeBattle_Move_Recycle)
        move.pbMoveFailed?(user, [], false)
        user.recyclableItem = :LEFTOVERS
        user.giveItem(:LEFTOVERS)
        move.pbMoveFailed?(user, [], false)

        assert_empty battle.messages
    end

    def test_recycle_recycles_the_users_item
        move, user, = scene_for(PokeBattle_Move_Recycle, user: { recyclable: :LEFTOVERS })

        refute move.pbMoveFailed?(user, [], true)
        move.pbEffectGeneral(user)

        assert_equal [[:recycleItem]], user.log
    end

    def test_recycle_scores_80
        move, user, target, = scene_for(PokeBattle_Move_Recycle)

        assert_equal 80, move.getEffectScore(user, target)
    end

    # Fling

    def fling(item = :LEFTOVERS, target: {}, user: {})
        move, user_battler, target_battler, battle = scene_for(PokeBattle_Move_Fling, user: { items: [item], **user },
                                                                                      target: target, category: 0)
        move.resolutionChoice(user_battler, nil)
        [move, user_battler, target_battler, battle]
    end

    def test_fling_consumes_its_item_and_hits_once
        move, user, = fling

        assert move.consumesItem?(user)
        assert_equal 1, move.pbNumHits(user, [])
    end

    def test_fling_announces_the_item_flung
        move, user, _target, battle = fling
        move.pbDisplayUseMessage(user, [])

        assert_equal ["User used Testmove!", "User flung its Leftovers!"], battle.messages
    end

    def test_fling_power_depends_on_the_item
        create_item(id: :PEARLOFWISDOM)
        create_item(id: :IRONBALL)
        create_item(id: :CHOICEBAND, flags: ["ChoiceLocking"])
        create_item(id: :HEATROCK, flags: ["WeatherRock"])
        create_item(id: :LIFEORB, flags: ["AttackerRecoil"])
        create_item(id: :EONDEW)
        items = %i[PEARLOFWISDOM IRONBALL CHOICEBAND HEATROCK LIFEORB EONDEW LEFTOVERS]
        powers = items.to_h { |item| [item, fling(item).first.pbBaseDamage(0, nil, nil)] }

        assert_equal({ PEARLOFWISDOM: 300, IRONBALL: 150, CHOICEBAND: 100, HEATROCK: 100, LIFEORB: 100, EONDEW: 100,
                       LEFTOVERS: 75, }, powers)
    end

    def test_fling_with_no_item_chosen_has_75_power
        move, = scene_for(PokeBattle_Move_Fling)

        assert_equal 75, move.pbBaseDamage(0, nil, nil)
    end

    def test_fling_applies_each_orbs_status
        statuses = { POISONORB: :applyPoison, FLAMEORB: :applyBurn, FROSTORB: :applyFrostbite, BIGROOT: :applyLeeched,
                     WATERBALLOON: :applyWaterlog, }
        results = statuses.keys.to_h do |item|
            create_item(id: item)
            move, user, target, = fling(item)
            move.pbEffectAgainstTarget(user, target)
            [item, target.log.map(&:first)]
        end

        assert_equal statuses.transform_values { |apply| [apply] }, results
    end

    def test_fling_applies_no_status_the_target_cannot_have
        logs = %i[POISONORB FLAMEORB FROSTORB BIGROOT WATERBALLOON].map do |item|
            create_item(id: item)
            move, user, target, = fling(item, target: { can_status: false })
            move.pbEffectAgainstTarget(user, target)
            target.log
        end

        assert_equal [[]] * 5, logs
    end

    def test_a_flung_eon_dew_lowers_each_of_the_targets_stats
        create_item(id: :EONDEW)
        move, user, target, = fling(:EONDEW)
        move.pbEffectAgainstTarget(user, target)

        assert_equal [[:lower, ALL_STATS_1]], target.log
    end

    def test_any_other_flung_item_triggers_on_the_target
        move, user, target, = fling
        move.pbEffectAgainstTarget(user, target)

        assert_equal [[:pbHeldItemTriggerCheck, :LEFTOVERS, true]], target.log
    end

    def test_a_substitute_blocks_the_flung_items_effect
        move, user, target, = fling
        target.damageState.substitute = true
        move.pbEffectAgainstTarget(user, target)

        assert_empty target.log
    end

    def test_after_flinging_the_item_is_used_up_and_thrown_in_triggers
        move, user, _target, battle = fling
        move.pbEndOfMoveUsageEffect(user, [], 1, [])

        assert_equal [[:consumeItem, :LEFTOVERS, false]], user.log
        assert_equal [user], battle.thrown_in
    end

    def test_an_item_no_longer_held_is_not_used_up
        move, user, _target, battle = fling
        user.removeItem(:LEFTOVERS)
        move.pbEndOfMoveUsageEffect(user, [], 1, [])

        assert_empty user.log
        assert_empty battle.thrown_in
    end

    def test_fling_forgets_its_item_after_use
        move, = fling
        move.resetMoveUsageState

        assert_nil chosen_item(move)
    end

    def test_the_movedex_lists_fling_powers_and_effects_including_eon_dew
        details = []
        fling.first.getDetailsForMoveDex(details)

        assert_includes details, "<u>100 BP</u>: Choice Items, Life Orb, Weather Rocks, Eon Dew"
        assert_equal ["<u>Lower every Stat</u>: Eon Dew"], details.last(1)
    end

    # NaturalGift

    def natural_gift(item = :ORANBERRY, user: {})
        move, user_battler, target_battler, battle = scene_for(PokeBattle_Move_NaturalGift, user: { items: [item], **user },
                                                                                            category: 0)
        move.resolutionChoice(user_battler, nil)
        [move, user_battler, target_battler, battle]
    end

    def register_berry_types(move)
        move.instance_variable_get(:@typeArray).each do |type, berries|
            create_type(id: type)
            berries.each { |berry| create_item(id: berry, flags: ["Berry"]) unless GameData::Item.exists?(berry) }
        end
    end

    def test_natural_gift_consumes_an_item_only_when_holding_a_berry
        with_berry, berry_user, = natural_gift
        without_berry, plain_user, = natural_gift(:LEFTOVERS)

        assert_equal [true, false], [with_berry.consumesItem?(berry_user), without_berry.consumesItem?(plain_user)]
    end

    def test_natural_gift_with_a_berry_can_be_chosen
        move, user, = natural_gift

        assert move.pbCanChooseMove?(user, true, true)
    end

    def test_natural_gift_takes_its_berrys_type
        move, user, = natural_gift(:SITRUSBERRY)
        register_berry_types(move)

        assert_equal :PSYCHIC, move.pbBaseType(user)
    end

    def test_natural_gift_is_normal_type_without_a_berry_or_a_registered_type
        unregistered, user, = natural_gift(:SITRUSBERRY)
        none, = natural_gift(:LEFTOVERS)

        assert_equal %i[NORMAL NORMAL], [unregistered.pbBaseType(user), none.pbBaseType(user)]
    end

    def test_natural_gift_announces_the_type_its_berry_gives
        move, user, _target, battle = natural_gift(:SITRUSBERRY)
        register_berry_types(move)
        move.pbDisplayUseMessage(user, [])

        assert_equal ["User used Testmove!", "The Sitrus Berry turned the attack Psychic-type!"], battle.messages
    end

    def test_natural_gift_with_no_berry_announces_only_its_use
        move, user, _target, battle = natural_gift(:LEFTOVERS)
        move.pbDisplayUseMessage(user, [])

        assert_equal ["User used Testmove!"], battle.messages
    end

    def test_after_natural_gift_the_berry_is_used_up
        move, user, = natural_gift
        move.pbEndOfMoveUsageEffect(user, [], 1, [])

        assert_equal [[:consumeItem, :ORANBERRY, false]], user.log
    end

    def test_natural_gift_uses_up_nothing_no_longer_held
        move, user, = natural_gift
        user.removeItem(:ORANBERRY)
        move.pbEndOfMoveUsageEffect(user, [], 1, [])

        assert_empty user.log
    end

    def test_natural_gift_forgets_its_berry_after_use
        move, = natural_gift
        move.resetMoveUsageState

        assert_nil chosen_item(move)
    end

    def test_the_movedex_lists_each_types_berries
        move, = natural_gift
        register_berry_types(move)
        details = []
        move.getDetailsForMoveDex(details)

        assert_equal 18, details.length
        assert_equal ["<u>Normal</u>: Chilanberry", "<u>Fire</u>: Cheriberry, Occaberry"], details.first(2)
    end

    # SwapItems (Switcheroo)

    def test_switcheroo_fails_for_a_wild_non_boss_user
        move, _user, target, battle = scene_for(PokeBattle_Move_SwapItems, wild: true)

        assert move.pbMoveFailed?(target, [], true)
        assert_equal ["But it failed, since this is a wild battle!"], battle.messages
    end

    def test_switcheroo_works_for_the_player_a_boss_or_outside_wild_battles
        results = [[:user, true], [:boss, true], [:target, false]].map do |who, wild|
            move, user, target, = scene_for(PokeBattle_Move_SwapItems, wild: wild, target: { boss: who == :boss })
            move.pbMoveFailed?(who == :user ? user : target, [], true)
        end

        assert_equal [false, false, false], results
    end

    def test_switcheroo_fails_silently_when_asked_to
        move, _user, target, battle = scene_for(PokeBattle_Move_SwapItems, wild: true)
        move.pbMoveFailed?(target, [], false)

        assert_empty battle.messages
    end

    def test_switcheroo_fails_against_a_target_it_cannot_exchange_with
        move, user, target, = scene_for(PokeBattle_Move_SwapItems)
        results = [true, false].map do |can|
            move.stub(:canExchangeItems?, can) { move.pbFailsAgainstTarget?(user, target, true) }
        end

        assert_equal [false, true], results
    end

    def test_switcheroo_exchanges_items_and_scores_the_exchange
        move, user, target, = scene_for(PokeBattle_Move_SwapItems)
        exchanged = []
        move.stub(:exchangeItems, ->(*pair) { exchanged.push(pair) }) { move.pbEffectAgainstTarget(user, target) }
        score = move.stub(:getExchangeItemEffectScore, ->(*pair) { pair == [user, target] ? 42 : 0 }) { move.getEffectScore(user, target) }

        assert_equal [[user, target]], exchanged
        assert_equal 42, score
    end

    # EatBerryRaiseDefenses1 (Stuff Cheeks)

    def test_stuff_cheeks_consumes_an_item_only_when_holding_a_berry
        move, user, target, = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: [:ORANBERRY] })

        assert_equal [true, false], [move.consumesItem?(user), move.consumesItem?(target)]
    end

    def test_stuff_cheeks_fails_without_a_berry
        move, user, _target, battle = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: [:LEFTOVERS] })

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, because User has no berries!"], battle.messages
    end

    def test_stuff_cheeks_fails_when_its_berry_cannot_be_eaten
        move, user, _target, battle = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: [:ORANBERRY], items_active: false })

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, because User cannot eat its berry!"], battle.messages
    end

    def test_stuff_cheeks_fails_silently_when_asked_to
        move, user, target, battle = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: [:ORANBERRY], items_active: false })
        move.pbMoveFailed?(user, [], false)
        move.pbMoveFailed?(target, [], false)

        assert_empty battle.messages
    end

    def test_stuff_cheeks_works_with_an_edible_berry
        move, user, = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: [:ORANBERRY] })

        refute move.pbMoveFailed?(user, [], true)
    end

    def test_stuff_cheeks_raises_both_defenses_then_eats_each_berry
        move, user, = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: %i[LEFTOVERS ORANBERRY] })
        move.pbEffectGeneral(user)

        assert_equal [[:raise, [:DEFENSE, 1, :SPECIAL_DEFENSE, 1]], [:pbHeldItemTriggerCheck, :ORANBERRY, false],
                      [:consumeItem, :ORANBERRY, true],], user.log
    end

    def test_stuff_cheeks_scores_the_buff_plus_40_a_berry
        move, user, target, = scene_for(PokeBattle_Move_EatBerryRaiseDefenses1, user: { items: %i[LEFTOVERS ORANBERRY] })
        score = move.stub(:getMultiStatUpEffectScore, ->(stats, *) { stats == [:DEFENSE, 1, :SPECIAL_DEFENSE, 1] ? 5 : 0 }) do
            move.getEffectScore(user, target)
        end

        assert_equal 45, score
    end

    # ForceAllEatBerry (Tea Time)

    def test_tea_time_ignores_substitutes_and_scores_60
        move, user, target, = scene_for(PokeBattle_Move_ForceAllEatBerry)

        assert move.ignoresSubstitute?(user)
        assert_equal 60, move.getEffectScore(user, target)
    end

    def test_tea_time_targets_only_battlers_with_a_berry_who_are_not_semi_invulnerable
        move, = scene_for(PokeBattle_Move_ForceAllEatBerry)
        targets = [{ items: [:ORANBERRY] }, { items: [:LEFTOVERS] }, { items: [:ORANBERRY], semi_invulnerable: true }]

        assert_equal([false, true, true], targets.map { |keywords| move.pbFailsAgainstTarget?(nil, ItemBattler.new(**keywords), false) })
    end

    def test_tea_time_fails_when_no_one_has_a_berry
        move, user, _target, battle = scene_for(PokeBattle_Move_ForceAllEatBerry)

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, because no one has any berries!"], battle.messages
    end

    def test_tea_time_failing_can_be_silent
        move, user, _target, battle = scene_for(PokeBattle_Move_ForceAllEatBerry)
        move.pbMoveFailed?(user, [], false)

        assert_empty battle.messages
    end

    def test_tea_time_works_when_anyone_has_a_berry
        move, user, = scene_for(PokeBattle_Move_ForceAllEatBerry, target: { items: [:ORANBERRY] })

        refute move.pbMoveFailed?(user, [], true)
    end

    def test_tea_time_announces_itself_and_each_target_eats_its_berries
        move, user, target, battle = scene_for(PokeBattle_Move_ForceAllEatBerry, target: { items: %i[LEFTOVERS ORANBERRY] })
        move.pbEffectGeneral(user)
        move.pbEffectAgainstTarget(user, target)

        assert_equal ["It's tea time! Everyone dug in to their Berries!"], battle.messages
        assert_equal [[:pbHeldItemTriggerCheck, :ORANBERRY, false], [:consumeItem, :ORANBERRY, true]], target.log
    end

    # GrantUserPearlOfWisdom (Rhythmic Ritual)

    def test_rhythmic_ritual_fails_when_the_user_cannot_hold_a_pearl
        create_item(id: :PEARLOFWISDOM, name: "Pearl of Wisdom")
        move, user, _target, battle = scene_for(PokeBattle_Move_GrantUserPearlOfWisdom, user: { can_add: false })

        assert move.pbMoveFailed?(user, [], true)
        assert_equal ["User cannot form a Pearl of Wisdom!"], battle.messages
    end

    def test_rhythmic_ritual_failing_can_be_silent
        move, user, _target, battle = scene_for(PokeBattle_Move_GrantUserPearlOfWisdom, user: { can_add: false })
        move.pbMoveFailed?(user, [], false)

        assert_empty battle.messages
    end

    def test_rhythmic_ritual_gives_the_user_a_pearl_of_wisdom
        create_item(id: :PEARLOFWISDOM, name: "Pearl of Wisdom")
        move, user, _target, battle = scene_for(PokeBattle_Move_GrantUserPearlOfWisdom)

        refute move.pbMoveFailed?(user, [], true)
        move.pbEffectGeneral(user)

        assert_equal [[:PEARLOFWISDOM], ["User forms a Pearl of Wisdom!"]], [user.items, battle.messages]
    end

    def test_rhythmic_ritual_scores_150
        move, user, target, = scene_for(PokeBattle_Move_GrantUserPearlOfWisdom)

        assert_equal 150, move.getEffectScore(user, target)
    end

    # GrantUserCrystalCaliburnChangeUserDiancieForm (Gemforged Oath)

    def oath(user: {})
        create_item(id: :CRYSTALCALIBURN, name: "Crystal Caliburn") unless GameData::Item.exists?(:CRYSTALCALIBURN)
        scene_for(PokeBattle_Move_GrantUserCrystalCaliburnChangeUserDiancieForm, user: { species: :DIANCIE, **user })
    end

    def test_gemforged_oath_fails_for_anyone_but_a_base_form_diancie_with_room
        cases = { { species: :CARBINK } => "But User can't use the move!",
                  { form: 1 } => "But User can't use it the way it is now!",
                  { can_add: false } => "But User can't hold the Crystal Caliburn!", }
        results = cases.keys.map do |user|
            move, user_battler, _target, battle = oath(user: user)
            [move.pbMoveFailed?(user_battler, [], true), battle.messages.last]
        end

        assert_equal(cases.values.map { |message| [true, message] }, results)
    end

    def test_gemforged_oath_fails_silently_when_asked_to
        messages = [{ species: :CARBINK }, { form: 1 }, { can_add: false }].flat_map do |user|
            move, user_battler, _target, battle = oath(user: user)
            move.pbMoveFailed?(user_battler, [], false)
            battle.messages
        end

        assert_empty messages
    end

    def test_gemforged_oath_works_for_a_base_form_diancie
        move, user, = oath

        refute move.pbMoveFailed?(user, [], true)
    end

    def test_gemforged_oath_gives_the_caliburn_and_changes_form
        move, user, = oath
        move.pbEffectGeneral(user)

        assert_equal [:CRYSTALCALIBURN], user.items
        assert_equal [[:pbChangeForm, 1, "User draws the Crystal Caliburn from the stone!"]], user.log
    end

    def test_gemforged_oath_scores_150
        move, user, target, = oath

        assert_equal 150, move.getEffectScore(user, target)
    end

    def test_gemforged_oath_plays_the_mega_evolution_animation_before_its_own
        move, user, target, battle = oath
        move.pbShowAnimation(:GEMFORGEDOATH, user, [target])

        assert_equal [["MegaEvolution", user], [:GEMFORGEDOATH, user]], battle.animations
    end
end
