require_relative "../../support/test_helper"

class BattleDecisionSyncTest < Minitest::Test
    def test_the_base_backend_runs_the_callers_default_option
        backend = BattleDecisionSync::LiveBackend.new

        assert_equal :default, backend.choose_option(nil, [], [], "", nil, 0) { :default }
    end
end
