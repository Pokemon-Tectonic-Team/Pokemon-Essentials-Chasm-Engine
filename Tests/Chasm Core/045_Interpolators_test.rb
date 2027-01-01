require_relative "../support/test_helper"

class InterpolatorTest < Minitest::Test
    def test_tween_interpolates_position_and_zoom
        sprite = Sprite.new
        interpolator = Interpolator.new
        interpolator.tween(sprite, [[Interpolator::X, 10], [Interpolator::ZOOM_X, 2.0]], 4)
        3.times { interpolator.update }

        assert_attributes({ x: 5.0, zoom_x: 1.5 }, sprite)
    end

    def test_tween_stops_after_its_frames
        interpolator = Interpolator.new
        interpolator.tween(Sprite.new, [[Interpolator::X, 10]], 2)
        2.times { interpolator.update }

        refute_predicate interpolator, :tweening?
    end

    def test_tween_starts_at_the_sprites_current_values
        sprite = Sprite.new
        sprite.x = 100
        interpolator = Interpolator.new
        interpolator.tween(sprite, [[Interpolator::X, 110]], 2)
        interpolator.update

        assert_equal 100, sprite.x
    end

    def test_tween_interpolates_opacity_and_color
        sprite = Sprite.new
        sprite.opacity = 200
        sprite.color = Color.new(0, 0, 0, 200)
        interpolator = Interpolator.new
        interpolator.tween(sprite, [[Interpolator::OPACITY, 100], [Interpolator::COLOR, Color.new(100, 50, 25, 100)]], 2)
        2.times { interpolator.update }

        assert_equal 150, sprite.opacity
        assert_equal [50, 25, 12.5, 150], [sprite.color.red, sprite.color.green, sprite.color.blue, sprite.color.alpha]
    end

    def test_a_disposed_sprite_is_not_tweened
        sprite = Sprite.new
        sprite.dispose
        interpolator = Interpolator.new
        interpolator.tween(sprite, [[Interpolator::X, 10]], 2)

        refute_predicate interpolator, :tweening?
    end

    def test_zero_frames_are_not_tweened
        interpolator = Interpolator.new
        interpolator.tween(Sprite.new, [[Interpolator::X, 10]], 0)

        refute_predicate interpolator, :tweening?
    end

    def test_update_without_a_tween_changes_nothing
        sprite = Sprite.new
        sprite.x = 3
        Interpolator.new.update

        assert_equal 3, sprite.x
    end
end

class RectInterpolatorTest < Minitest::Test
    def test_it_starts_at_the_old_rect
        interpolator = RectInterpolator.new(Rect.new(0, 0, 10, 10), Rect.new(10, 10, 20, 20), 2)
        rect = Rect.new
        interpolator.set(rect)

        assert_equal [0, 0, 10, 10], [rect.x, rect.y, rect.width, rect.height]
    end

    def test_update_interpolates_position_and_size
        interpolator = RectInterpolator.new(Rect.new(0, 0, 10, 10), Rect.new(10, 10, 20, 20), 2)
        interpolator.update
        interpolator.update
        rect = Rect.new
        interpolator.set(rect)

        assert_equal [5, 5, 15, 15], [rect.x, rect.y, rect.width, rect.height]
    end

    def test_a_shrinking_rect_stays_positive
        interpolator = RectInterpolator.new(Rect.new(0, 0, 20, 20), Rect.new(5, 5, 5, 5), 2)
        interpolator.update
        interpolator.update
        rect = Rect.new
        interpolator.set(rect)

        assert_equal [2.5, 2.5, 12.5, 12.5], [rect.x, rect.y, rect.width, rect.height]
    end

    def test_done_after_the_frames_plus_one_update
        interpolator = RectInterpolator.new(Rect.new(0, 0, 1, 1), Rect.new(2, 2, 1, 1), 1)

        refute_predicate interpolator, :done?
        interpolator.update

        refute_predicate interpolator, :done?
        interpolator.update

        assert_predicate interpolator, :done?
    end

    def test_frames_are_at_least_one
        interpolator = RectInterpolator.new(Rect.new(0, 0, 1, 1), Rect.new(2, 2, 1, 1), 0)
        interpolator.update

        refute_predicate interpolator, :done?
    end
end

class PointInterpolatorTest < Minitest::Test
    def test_it_starts_at_the_old_point
        interpolator = PointInterpolator.new(0, 0, 10, 20, 2)

        assert_attributes({ x: 0, y: 0 }, interpolator)
    end

    def test_update_interpolates_the_point
        interpolator = PointInterpolator.new(0, 0, 10, 20, 2)
        interpolator.update
        interpolator.update

        assert_attributes({ x: 5.0, y: 10.0 }, interpolator)
    end

    def test_done_after_the_frames_plus_one_update
        interpolator = PointInterpolator.new(0, 0, 10, 20, 1)
        interpolator.update

        refute_predicate interpolator, :done?
        interpolator.update

        assert_predicate interpolator, :done?
    end

    def test_restart_resets_the_point
        interpolator = PointInterpolator.new(0, 0, 10, 20, 2)
        interpolator.update
        interpolator.update
        interpolator.restart(1, 2, 3, 4, 2)

        assert_attributes({ x: 1, y: 2 }, interpolator)
        refute_predicate interpolator, :done?
    end
end
