require_relative "../../../support/test_helper"
require_relative "../../../support/graphics_folder"

# Lights drawn over map events
module LightEffectTestSupport
    LIGHTS = %w[base_light abyssal_light totem_light totem_light_blue dragon_flame halo_light television_glow lamp]
             .to_h { |name| ["Graphics/Pictures/Light Effects/#{name}", [64, 64]] }
    IMAGES = LIGHTS.merge("Graphics/Pictures/Waypoints/waypoint_activation" => [64 * 32, 64]).freeze
    HELPER_ZOOM = 2.0

    # Stands in for a map event, at the given place on screen
    FakeEvent = Struct.new(:id, :name, :screen_x, :screen_y, :screen_z, :opacity, :character_name)
    FakeMap = Struct.new(:map_id, :events)
    FakeScreen = Struct.new(:tone)

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def setup
        $game_map = FakeMap.new(7, {})
        $game_screen = FakeScreen.new(Tone.new(10, 20, 30, 40))
        $game_self_switches = {}
        $game_switches = {}
        @event = FakeEvent.new(3, "light", 100, 200, 50, 255, "Val")
    end

    def teardown
        $game_map = $game_screen = $game_self_switches = $game_switches = nil
    end

    def sprite(light) = light.instance_variable_get(:@light)

    def set_self_switch(switch) = $game_self_switches[[7, @event.id, switch]] = true

    # Updates the light, finding the event's place on screen as given: from ScreenPosHelper, from
    # the event itself when there is no helper, or from the event when checking for one fails
    def update(light, placement = :helper)
        case placement
        when :helper
            ScreenPosHelper.stub(:pbScreenZoomX, HELPER_ZOOM) do
                ScreenPosHelper.stub(:pbScreenZoomY, HELPER_ZOOM) { light.update }
            end
        when :event then Object.stub(:const_defined?, false) { light.update }
        when :unknown then Object.stub(:const_defined?, ->(*) { raise NameError }) { light.update }
        end
        return light
    end

    def build(light_class) = light_class.new(@event)

    # The zoom of a light updated in each way of finding the event's place
    def zooms(light_class)
        return %i[helper event unknown].map { |placement| sprite(update(build(light_class), placement)).zoom_x }
    end
end

class LightEffectTest < Minitest::Test
    include LightEffectTestSupport

    def test_a_light_shows_its_named_graphic
        light = LightEffect.new(@event, nil, nil, "lamp")

        assert_equal "Graphics/Pictures/Light Effects/lamp", sprite(light).name
    end

    def test_a_light_with_no_graphic_of_its_name_shows_the_default
        names = [nil, "", "missing"].map { |filename| sprite(LightEffect.new(@event, nil, nil, filename)).name }

        assert_equal ["Graphics/Pictures/Light Effects/base_light"] * 3, names
    end

    def test_a_light_is_on_the_current_map_unless_given_one
        other = FakeMap.new(8, {})

        maps = [LightEffect.new(@event), LightEffect.new(@event, nil, other)].map { |light| light.instance_variable_get(:@map) }

        assert_equal [$game_map, other], maps
    end

    def test_dispose_disposes_the_light
        light = LightEffect.new(@event)

        light.dispose

        assert_predicate sprite(light), :disposed?
        assert_predicate light, :disposed?
    end

    def test_a_basic_light_follows_the_event
        light = sprite(update(LightEffect_Basic.new(@event)))

        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_Basic)
        assert_equal [100, 200], [light.x, light.y]
    end

    def test_a_day_night_light_shows_only_at_night
        PBDayNight.stub(:getShade, 0) do
            assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_DayNight)
        end
        PBDayNight.stub(:getShade, 255) do
            assert_equal 0, sprite(update(LightEffect_DayNight.new(@event))).opacity
        end
    end

    def test_an_abyss_light_has_its_own_default_and_follows_the_event
        assert_equal "Graphics/Pictures/Light Effects/abyssal_light", sprite(LightEffect_Abyss.new(@event)).name
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_Abyss)
    end

    def test_a_dragon_flame_flickers_around_the_event
        light = update(LightEffect_DragonFlame.new(@event))

        assert_equal ["Graphics/Pictures/Light Effects/dragon_flame", 100, 200], [sprite(light).name, sprite(light).x, sprite(light).y]
    end

    def test_a_tv_glow_has_its_own_default
        assert_equal "Graphics/Pictures/Light Effects/television_glow", sprite(LightEffect_TVGlow.new(@event)).name
    end
end

# Lights whose opacity pulses, until a self switch turns them off
class PulsingLightEffectTest < Minitest::Test
    include LightEffectTestSupport

    def test_a_crystal_glow_pulses_around_the_event
        light = update(LightEffect_Crystal.new(@event))

        assert_equal (80 + (40 * Math.sin(1 / 8.0))).floor, sprite(light).opacity
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_Crystal)
    end

    def test_a_crystal_glow_goes_out_for_good_once_its_a_switch_is_on
        light = LightEffect_Crystal.new(@event)
        set_self_switch("A")
        update(light)
        $game_self_switches.clear

        update(light)

        assert_equal 0, sprite(light).opacity
    end

    def test_a_golden_glow_pulses_around_the_event
        light = update(LightEffect_GoldenGlow.new(@event))

        assert_equal (80 + (40 * Math.sin(1 / 8.0))).floor, sprite(light).opacity
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_GoldenGlow)
    end

    def test_a_golden_glow_goes_out_for_good_once_its_d_switch_is_on
        light = LightEffect_GoldenGlow.new(@event)
        set_self_switch("D")
        update(light)
        $game_self_switches.clear

        update(light)

        assert_equal 0, sprite(light).opacity
    end

    def test_a_summon_totem_aura_shows_once_the_game_is_won
        $game_switches[DEFEATED_ELITE_FOUR_GLOBAL] = true

        light = update(LightEffect_SummonTotemAura.new(@event))

        assert_equal [(80 + (40 * Math.sin(1 / 8.0))).floor] * 2, [sprite(light).opacity, @event.opacity]
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_SummonTotemAura)
    end

    def test_a_summon_totem_aura_is_hidden_before_the_game_is_won
        assert_equal 0, sprite(update(LightEffect_SummonTotemAura.new(@event))).opacity
    end

    def test_a_condensed_light_pulses_above_the_event
        light = update(LightEffect_Condensed.new(@event))

        assert_equal [(120 + (20 * Math.sin(1 / 12.0))).floor, 168], [sprite(light).opacity, sprite(light).y]
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_Condensed)
    end

    def test_a_condensed_light_is_hidden_on_an_event_with_no_graphic
        @event.character_name = ""

        assert_equal 0, sprite(update(LightEffect_Condensed.new(@event))).opacity
    end
end

# An avatar totem's light, with the animation played when it is activated
class TotemLightEffectTest < Minitest::Test
    include LightEffectTestSupport

    # Builds the light without playing its sound, which only caches it
    def build(light_class)
        light = light_class.allocate
        light.stub(:pbSEPlay, nil) { light.send(:initialize, @event) }
        return light
    end

    def totem = build(LightEffect_Totem)

    def test_a_totem_glows_around_the_event
        light = update(totem)

        assert_equal [(80 + (40 * Math.sin(1 / 8.0))).floor, 50], [sprite(light).opacity, sprite(light).z]
        assert_equal [HELPER_ZOOM, 1.0, 1.0], zooms(LightEffect_Totem)
    end

    def test_a_totem_turns_blue_while_its_a_switch_is_on
        light = totem
        set_self_switch("A")
        update(light)
        blue = sprite(light).name
        $game_self_switches.clear

        update(light)

        assert_equal ["Graphics/Pictures/Light Effects/totem_light_blue", "Graphics/Pictures/Light Effects/totem_light"],
                     [blue, sprite(light).name]
    end

    def test_dispose_disposes_the_activation_animation_too
        light = totem
        activation = light.instance_variable_get(:@activationSprite)

        light.dispose

        assert_predicate activation, :disposed?
        assert_predicate sprite(light), :disposed?
    end
end

# Making a map's spritesets adds the light each event's name asks for
class LightEffectSpritesetTest < Minitest::Test
    include LightEffectTestSupport

    FakeGlobal = Struct.new(:dragonFlamesCount)

    # Stands in for a map's spriteset, recording the sprites added to it
    class FakeSpriteset
        attr_reader :map, :added

        def initialize(map)
            @map = map
            @added = []
        end

        def addUserSprite(sprite, _event_id = nil) = @added.push(sprite)
    end

    def teardown
        super
        $PokemonGlobal = nil
    end

    def test_each_event_named_for_a_light_gets_one
        names = ["outdoorlight(lamp)", "outdoorlight", "abysslight", "light(lamp)", "crystalglow", "goldenglow",
                 "condensedlight", "summontotemaura", "light", "Shopkeeper"]
        events = names.each_with_index.to_h { |name, i| [i, FakeEvent.new(i, name, 0, 0, 0, 255, "Val")] }
        spriteset = FakeSpriteset.new(FakeMap.new(7, events))
        $PokemonGlobal = FakeGlobal.new(0)

        Events.onSpritesetCreate.trigger(nil, spriteset, nil)

        assert_equal [LightEffect_DayNight, LightEffect_DayNight, LightEffect_Abyss, LightEffect_Basic, LightEffect_Crystal,
                      LightEffect_GoldenGlow, LightEffect_Condensed, LightEffect_SummonTotemAura, LightEffect_Basic],
                     spriteset.added.map(&:class)
    end
end
