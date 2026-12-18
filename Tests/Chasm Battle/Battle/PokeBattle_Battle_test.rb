require_relative "../../support/test_helper"

# pbGetOpposingIndicesInOrder (which foes count as most opposite a battler), and the party and
# owner queries.
class PokeBattleBattleTest < Minitest::Test
    # Has only side sizes.
    class SizedBattle < PokeBattle_Battle
        def initialize(side_sizes) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = side_sizes
        end
    end

    def order(side_sizes, index) = SizedBattle.new(side_sizes).pbGetOpposingIndicesInOrder(index)

    # A Cable Club client sees itself as side 0 and the other client's battler i
    # as i ^ 1, so each client's answer for a battler has to be the same battler.
    def test_each_side_orders_its_foes_as_the_mirrored_battle_does
        mismatches = []
        [1, 2, 3].product([1, 2, 3]).each do |sizes|
            (1...(sizes[1] * 2)).step(2).each do |index|
                mirrored = order(sizes.reverse, index ^ 1).map { |i| i ^ 1 }
                mismatches.push([sizes, index]) if order(sizes, index) != mirrored
            end
        end

        assert_empty mismatches
    end

    def test_the_middle_foe_in_triples_breaks_ties_as_the_middle_player_does
        assert_equal [2, 4, 0], order([3, 3], 3)
    end

    # Party and owner queries

    # Two player trainers in triples, sharing party1 from the starts given.
    class PartyBattle < PokeBattle_Battle
        def initialize(party, starts: [0, 3]) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = [3, 3]
            @player = %i[first second]
            @party1 = party
            @party1starts = starts
        end
    end

    # A party member that is able when able is true, recording the able parameters it was given.
    Member = Struct.new(:hp, :totalhp, :able, :params) do
        def able?(_ignorePacifist, params) = (self.params = params) && able
    end

    def test_the_first_of_two_trainers_in_triples_controls_two_positions
        battle = PartyBattle.new([])

        assert_equal [2, 1], [battle.pbNumPositions(0, 0), battle.pbNumPositions(0, 1)]
    end

    def test_able_count_counts_able_members_under_each_ones_parameters
        party = [Member.new(able: true), nil, Member.new(able: false), Member.new(able: true)]
        battle = PartyBattle.new(party)
        count = battle.stub(:getAbleParametersByBattlerIndex, ->(i, idxBattler) { [i, idxBattler] }) { battle.pbAbleCount(2) }

        assert_equal [2, [0, 2], [3, 2]], [count, party[0].params, party[3].params]
    end

    def last_above_half(hps, index, idxTrainer: 0)
        party = hps.map { |hp| hp && Member.new(hp: hp, totalhp: 10) }
        PartyBattle.new(party).isLastAboveHalfHealthInTeam?(index, 0, idxTrainer)
    end

    def test_the_only_team_member_above_half_health_is_the_last
        assert last_above_half([5, nil, 6, 10], 2)
        refute last_above_half([5, nil, 6, 10], 0)
    end

    def test_no_member_is_the_last_above_half_when_two_or_none_are
        refute last_above_half([6, 7, 1], 0)
        refute last_above_half([1, 2, 3], 0)
    end

    def test_only_the_trainers_own_team_counts
        assert last_above_half([10, 1, 1, 10, 1], 3, idxTrainer: 1)
    end
end
