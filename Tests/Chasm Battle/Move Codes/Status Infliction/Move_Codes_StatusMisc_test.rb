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

    def statuses_from_calamitous_slash(weather, attack:, sp_atk:, substitute: false)
        target = StatusTestBattler.new
        target.damageState.substitute = substitute
        target.stub(:pbAttack, attack) do
            target.stub(:pbSpAtk, sp_atk) { calamitous_slash(weather).pbAdditionalEffect(TestBattler.new, target) }
        end
        target.statuses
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

    def test_calamitous_slash_scores_no_status_outside_eclipse
        assert_equal 0, calamitous_slash(:None).getTargetAffectingEffectScore(TestBattler.new, StatusTestBattler.new)
    end
end
