require_relative "../../support/test_helper"

# The battler indices an online battle exchanges with the peer.
class BattleCableClubTest < Minitest::Test
    def test_the_peers_index_flips_the_side_but_keeps_no_battler
        assert_equal([-1, 1, 0, 3, 2, 5, 4], (-1..5).map { |index| CableClub.peer_index(index) })
    end
end

# The priority calculation of an online battle, which both clients run with their sides swapped.
class CableClubPriorityTest < Minitest::Test
    # A double battle of battlers with equal speed, with no abilities or items. Every roll is 0.
    class PriorityBattle < PokeBattle_CableClub
        Field = Struct.new(:none) do
            def effectActive?(_effect) = false
        end

        attr_reader :battlers, :found, :rolls

        def initialize(client_id, fainted:) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = [2, 2]
            @client_id = client_id
            @field = Field.new
            @battlers = Array.new(4) { |i| Battler.new(index: i, battle: self, fainted: fainted.include?(i)) }
            @choices = Array.new(4) { [:None, 0, nil, -1] }
            @priority = []
            @found = {}
            @rolls = []
        end

        def choose_move(index, target) = @choices[index] = [:UseMove, 0, Move.new(0), target]

        # The battlers in order, by index.
        def order = @priority.map { |entry| entry[0].index }

        def getMovePriority(*) = 0

        def pbRandom(max)
            @rolls.push(max)
            0
        end
    end

    Move = Struct.new(:priority) do
        def pbTarget(_user) = GameData::Target.get(:NearFoe)
        def cannotRedirect? = false
    end

    # Records the targets it finds.
    class Battler < TestBattler
        def opposes?(other) = (index & 1) != ((other.respond_to?(:index) ? other.index : other) & 1)
        def near?(other) = index != other.index
        def eachActiveAbility; end
        def eachOpposing(&) = others.select { |b| opposes?(b) }.each(&)
        def eachAlly(&) = others.reject { |b| opposes?(b) }.each(&)

        def pbFindTargets(preTarget, move, user)
            super.tap { |targets| @battle.found[index] = targets.map(&:index) }
        end

        private

        def others = @battle.battlers.reject { |b| b.index == index || b.fainted? }
    end

    def calculate(client_id, fainted: [])
        battle = PriorityBattle.new(client_id, fainted: fainted)
        yield battle
        battle.pbCalculatePriority(true)
        battle
    end

    def test_both_clients_order_tied_battlers_the_same_way
        orders = [0, 1].map { |client_id| calculate(client_id) { nil }.order }

        assert_equal [[3, 2, 1, 0], [2, 3, 0, 1]], orders
    end

    # Battler 0 of client 0, which client 1 has at 1, targets a battler.
    def test_a_target_is_found_on_the_side_it_is_on
        found = [[0, 3], [1, 2]].each_with_index.map do |(user, target), client_id|
            calculate(client_id) { |battle| battle.choose_move(user, target) }.found
        end

        assert_equal [{ 0 => [3] }, { 1 => [2] }], found
    end

    def test_both_clients_fall_back_from_a_fainted_foe_to_the_other_foe
        battles = [[0, 3], [1, 2]].each_with_index.map do |(user, target), client_id|
            calculate(client_id, fainted: [target]) { |battle| battle.choose_move(user, target) }
        end

        assert_equal [{ 0 => [1] }, { 1 => [0] }], battles.map(&:found)
        assert_equal battles[0].rolls, battles[1].rolls
    end

    def test_both_clients_roll_the_same_for_an_unpicked_target
        battles = [0, 1].map do |client_id|
            calculate(client_id) { |battle| battle.choose_move(client_id, -1) }
        end

        assert_equal [{ 0 => [1] }, { 1 => [0] }], battles.map(&:found)
        assert_equal battles[0].rolls, battles[1].rolls
    end

    def test_the_battlers_keep_their_indices_during_the_calculation
        battle = PriorityBattle.new(1, fainted: [])
        battle.choose_move(1, 2)
        seen = nil
        battle.stub(:getMovePriority, ->(*) { seen = battle.battlers.map(&:index) and 0 }) { battle.pbCalculatePriority(true) }

        assert_equal [0, 1, 2, 3], seen
    end
end
