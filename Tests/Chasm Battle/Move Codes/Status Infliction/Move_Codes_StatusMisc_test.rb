require_relative "../../../support/test_helper"

# A target that can be burned or frostbitten, recording each status applied instead of applying it.
class StatusTestBattler < TestBattler
    attr_reader :statuses

    def initialize(**)
        super
        @statuses = []
    end

    def canBurn?(_user, _showMessages, _move = nil)
        true
    end

    def canFrostbite?(_user, _showMessages, _move = nil)
        true
    end

    def applyBurn(_user = nil, _msg = nil, **)
        @statuses << :BURN
    end

    def applyFrostbite(_user = nil, _msg = nil, **)
        @statuses << :FROSTBITE
    end
end

class StatusMiscMoveCodesTest < Minitest::Test
    # Calamitous Slash (BurnOrFrostbiteTargetBasedOnHigherStatIfInEclipse)

    # A new move record each call, so one test can build several.
    def calamitous_slash(weather)
        @moves_built = @moves_built.to_i + 1
        make_move(PokeBattle_Move_BurnOrFrostbiteTargetBasedOnHigherStatIfInEclipse,
                  battle: WeatherTestBattle.new(weather: weather), id: :"TESTMOVE#{@moves_built}")
    end

    # Yields a target with the given attacking stats.
    def with_target(attack:, sp_atk:, substitute: false)
        target = StatusTestBattler.new
        target.damageState.substitute = substitute
        target.stub(:pbAttack, attack) { target.stub(:pbSpAtk, sp_atk) { yield target } }
    end

    def statuses_from_calamitous_slash(weather, **stats)
        with_target(**stats) do |target|
            calamitous_slash(weather).pbAdditionalEffect(TestBattler.new, target)
            target.statuses
        end
    end

    # The move's AI score for a target, with a burn worth 40 and a frostbite worth 25.
    def burn_or_frostbite_score(move, **stats)
        move.stub(:getBurnEffectScore, 40) do
            move.stub(:getFrostbiteEffectScore, 25) do
                with_target(**stats) { |target| move.getTargetAffectingEffectScore(TestBattler.new, target) }
            end
        end
    end

    def test_calamitous_slash_in_eclipse_burns_a_physical_attacker
        assert_equal [:BURN], statuses_from_calamitous_slash(:Eclipse, attack: 120, sp_atk: 80)
    end

    def test_calamitous_slash_in_eclipse_frostbites_a_special_attacker
        assert_equal [:FROSTBITE], statuses_from_calamitous_slash(:RingEclipse, attack: 80, sp_atk: 120)
    end

    def test_calamitous_slash_has_no_status_outside_eclipse_or_through_a_substitute
        assert_empty statuses_from_calamitous_slash(:Moonglow, attack: 120, sp_atk: 80)
        assert_empty statuses_from_calamitous_slash(:Eclipse, attack: 120, sp_atk: 80, substitute: true)
    end

    def test_calamitous_slash_scores_the_status_it_would_inflict_only_in_eclipse
        assert_equal 40, burn_or_frostbite_score(calamitous_slash(:Eclipse), attack: 120, sp_atk: 80)
        assert_equal 0, burn_or_frostbite_score(calamitous_slash(:None), attack: 120, sp_atk: 80)
    end

    # Frostfire Blast (TwoTurnAttackBurnOrFrostbiteTargetBasedOnHigherStat)

    def frostfire_blast
        make_move(PokeBattle_Move_TwoTurnAttackBurnOrFrostbiteTargetBasedOnHigherStat)
    end

    def test_frostfire_blast_attacking_turn_frostbites_a_special_attacker
        statuses = with_target(attack: 80, sp_atk: 120) do |target|
            frostfire_blast.pbAttackingTurnEffect(TestBattler.new, target)
            target.statuses
        end

        assert_equal [:FROSTBITE], statuses
    end

    def test_frostfire_blast_scores_the_status_it_would_inflict
        assert_equal 25, burn_or_frostbite_score(frostfire_blast, attack: 80, sp_atk: 120)
    end
end
