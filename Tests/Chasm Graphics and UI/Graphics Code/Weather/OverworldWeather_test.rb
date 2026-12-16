require_relative "../../../support/test_helper"
require_relative "../../../support/graphics_folder"

# The weather drawn over the map: particles that fall across the screen, and tiles that drift
module OverworldWeatherTestSupport
    PARTICLE_SIZE = [32, 32].freeze
    TILE_SIZE = [128, 128].freeze
    PARTICLES = %w[storm blizzard sandstorm].flat_map { |name| (1..4).map { |i| "#{name}_#{i}" } }
    TILES = %w[blizzard_tile sandstorm_tile fog_tile dust_tile].freeze
    IMAGES = PARTICLES.to_h { |name| ["Graphics/Weather/#{name}", PARTICLE_SIZE] }
                      .merge(TILES.to_h { |name| ["Graphics/Weather/#{name}", TILE_SIZE] }).freeze

    # Stands in for $game_map: where the map has scrolled to, and its fog
    FakeMap = Struct.new(:map_id, :display_x, :display_y, :fog_name, :fog_hue, :fog_opacity, :fog_blend_type,
                         :fog_zoom, :fog_sx, :fog_sy)

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def setup
        $game_map = FakeMap.new(1, 0, 0)
        @weather = OverworldWeather.new(Viewport.new(0, 0, Graphics.width, Graphics.height))
    end

    def teardown
        $game_map = nil
    end

    def start(type, strength) = @weather.updateWeatherSettings(type, strength, 0)
    def particles = @weather.instance_variable_get(:@particles)
    def tiles = @weather.instance_variable_get(:@tiles)
    def graphics = @weather.instance_variable_get(:@particleBitmaps) + [@weather.instance_variable_get(:@tileBitmap)].compact
end

class OverworldWeatherTest < Minitest::Test
    include OverworldWeatherTestSupport

    def test_a_weather_has_a_hidden_sprite_for_each_particle_and_tile
        assert_equal [60, 60], [particles.length, tiles.length]
        refute((particles + tiles).any?(&:visible))
    end

    def test_a_weather_shows_as_many_particles_as_its_strength_allows
        start(:Snow, 5)

        assert_equal 30, particles.count(&:visible)
    end

    # Each raindrop has a splash, so rain shows an even number
    def test_rain_shows_half_as_many_particles_in_pairs
        start(:Rain, 5)

        assert_equal 14, particles.count(&:visible)
    end

    def test_changing_only_the_strength_moves_towards_it
        start(:Snow, 5)
        @weather.updateWeatherSettings(:Snow, 10, 4)

        @weather.update_strength

        assert_in_delta 5.25, @weather.strength
    end

    def test_a_new_weather_lets_go_of_the_old_one_s_graphics
        start(:Blizzard, 5)
        old = graphics

        @weather.newWeather(:Sandstorm, 5)

        assert(old.all?(&:disposed?))
        assert_equal ["Graphics/Weather/sandstorm_tile"], tiles.map { |tile| tile.bitmap.path }.uniq
    end

    def test_a_new_weather_keeps_the_particles_it_shares_with_the_old
        start(:Rain, 5)
        old = graphics

        @weather.updateWeatherSettings(:Storm, 5, 0)

        refute(old.any?(&:disposed?))
    end

    def test_dispose_disposes_every_sprite_and_graphic
        start(:Blizzard, 5)
        old = graphics

        @weather.dispose

        assert((particles + tiles + old).all?(&:disposed?))
        assert_predicate @weather.instance_variable_get(:@viewport), :disposed?
    end

    def test_dispose_needs_no_tile_graphic
        start(:Snow, 5)

        @weather.dispose

        assert(particles.all?(&:disposed?))
    end

    def test_a_particle_lives_until_its_lifetime_runs_out
        particle = particles[0]
        particle.lifetime = Graphics.delta_s / 2

        assert_equal [true, false], [particle.update_lifetime, particle.update_lifetime]
    end
end

# Clouds, fog and lightning
class OverworldWeatherSkyTest < Minitest::Test
    include OverworldWeatherTestSupport

    def teardown
        super
        $Options.flashing = 0
    end

    def cover_clouds
        @weather.stub(:playerIsOutdoors?, true) do
            @weather.stub(:pbGetTimeNow, Time.new(2026, 6, 1, 12)) { @weather.updateCloudCover }
        end
    end

    def test_clouds_cover_an_outdoor_map
        start(:Rain, 5)

        cover_clouds

        assert_equal ["clouds_fog_texture_high_contrast", 2], [$game_map.fog_name, $game_map.fog_blend_type]
    end

    def test_clouds_are_fainter_under_a_glass_ceiling
        start(:Rain, 5)
        cover_clouds
        open_sky = $game_map.fog_opacity
        $game_map.map_id = GLASS_CEILING_MAPS.first

        cover_clouds

        assert_equal open_sky / 2, $game_map.fog_opacity
    end

    def test_the_default_fog_is_clear
        @weather.applyDefaultFog

        assert_equal ["darkness", 0], [$game_map.fog_name, $game_map.fog_opacity]
    end

    def test_a_brighter_flash_is_more_opaque_up_to_fully
        alphas = [0, 1, 2].map { |intensity| @weather.flash_color(intensity).alpha }

        assert_equal [160, 235, 255], alphas
    end

    def test_a_stronger_storm_flashes_brighter
        start(:Storm, 10)

        intensity = @weather.stub(:rand, 0.25) { @weather.random_flash_intensity }

        assert_in_delta 0.75, intensity
    end

    def test_a_storm_waits_less_between_flashes_the_stronger_it_is
        start(:Storm, 10)

        @weather.stub(:rand, 4) { @weather.update_flashes }

        assert_in_delta 2.0, @weather.instance_variable_get(:@time_until_flash)
    end
end

# Where particles and tiles are placed as they move
class OverworldWeatherMovementTest < Minitest::Test
    include OverworldWeatherTestSupport

    def reset(particle) = @weather.stub(:rand, 0) { @weather.reset_particle(particle) }

    # Sand blows sideways, so it comes in from the right
    def test_a_particle_moving_mostly_sideways_starts_right_of_the_screen
        start(:Sandstorm, 10)
        particle = particles[0]

        reset(particle)

        assert_equal [Graphics.width, Graphics.height], [particle.x, particle.y]
        assert_operator particle.lifetime, :>, 0
    end

    def test_a_particle_moving_mostly_down_starts_above_the_screen
        start(:Snow, 10)
        particle = particles[0]

        reset(particle)

        assert_equal [-PARTICLE_SIZE[0], -PARTICLE_SIZE[1]], [particle.x, particle.y]
    end

    def test_a_raindrop_s_splash_is_where_it_lands
        start(:Rain, 10)
        raindrop = particles[0]
        raindrop.x = 100
        raindrop.y = 50

        @weather.setSplashForRaindrop(raindrop)

        assert_equal [100 - (PARTICLE_SIZE[0] / 2), 50 + PARTICLE_SIZE[1], true], [particles[1].x, particles[1].y, particles[1].visible]
    end

    def test_tiles_lie_side_by_side_in_rows
        start(:Fog, 10)
        tiles_wide = @weather.instance_variable_get(:@tiles_wide)

        @weather.update_tiles

        assert_equal [TILE_SIZE[0], TILE_SIZE[1]], [tiles[1].x - tiles[0].x, tiles[tiles_wide].y - tiles[0].y]
    end
end
