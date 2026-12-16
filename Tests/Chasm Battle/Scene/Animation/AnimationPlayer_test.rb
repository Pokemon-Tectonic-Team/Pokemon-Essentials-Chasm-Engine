require_relative "../../../support/test_helper"

# PBAnimation as a list of frames.
class AnimationPlayerTest < Minitest::Test
    def test_an_animation_yields_each_of_its_frames
        animation = PBAnimation.allocate
        animation.instance_variable_set(:@array, [:first, :second])

        assert_equal [:first, :second], animation.each.to_a
    end
end
