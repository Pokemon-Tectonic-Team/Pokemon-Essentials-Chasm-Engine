require_relative "../../../support/test_helper"
require_relative "../../../support/graphics_folder"

# The battle's command menu: a button for each command, highlighting the chosen one
class CommandMenuDisplayTest < Minitest::Test
    BUTTON_WIDTH = 130 # Half the cursor graphic: each button's plain and highlighted looks sit side by side
    IMAGES = {
        "Graphics/Pictures/Battle/overlay_command" => [512, 96],
        "Graphics/Pictures/Battle/cursor_command" => [BUTTON_WIDTH * 2, 598],
        "Graphics/Pictures/Battle/last_ball_reminder" => [64, 64],
        "Graphics/Items/POKEBALL" => [48, 48],
    }.freeze
    WILD = 0
    TRAINER = 5

    # Stands in for the battle, which says whether the last ball thrown can be thrown again
    FakeBattle = Struct.new(:canRepeatLastPokeball?, :lastUsedPokeball)

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def setup
        create_item(id: :POKEBALL, id_number: 1)
        create_item(id: :ULTRABALL, id_number: 2)
        @battle = FakeBattle.new(false, nil)
    end

    def menu = @menu ||= CommandMenuDisplay.new(Viewport.new(0, 0, Graphics.width, Graphics.height), 100, @battle)
    def sprite(name) = menu.instance_variable_get(:@sprites)[name]
    def buttons = (0...6).map { |i| sprite("button_#{i}") }

    def test_buttons_sit_in_two_rows_of_three_along_the_bottom
        left = Graphics.width - 490
        top = Graphics.height - 96 + 6
        columns = [left, left + BUTTON_WIDTH + 4, left + ((BUTTON_WIDTH + 4) * 2)]
        rows = [top, top + CommandMenuDisplay::BUTTON_HEIGHT - 4]

        positions = buttons.map { |button| [button.x, button.y] }

        assert_equal rows.product(columns).map(&:reverse), positions
    end

    def test_the_chosen_button_is_highlighted_above_the_rest
        menu.setIndexAndMode(1, WILD)

        looks = buttons.first(3).map { |button| [button.src_rect.x, button.z] }

        assert_equal [[0, 102], [BUTTON_WIDTH, 103], [0, 102]], looks
    end

    def test_each_button_shows_its_mode_s_command
        menu.setIndexAndMode(0, TRAINER)

        labels = buttons.map { |button| button.src_rect.y / CommandMenuDisplay::BUTTON_HEIGHT }

        assert_equal CommandMenuDisplay::MODES[TRAINER], labels
    end

    def test_the_last_ball_reminder_sits_halfway_down_the_left
        reminder = sprite("lastBallReminder")

        assert_equal [0, (Graphics.height / 2) - 32], [reminder.x, reminder.y]
    end

    def test_the_last_ball_reminder_shows_the_ball_if_it_can_be_thrown_again
        @battle = FakeBattle.new(true, :ULTRABALL)

        menu.setIndexAndMode(0, WILD)

        assert_equal [true, :ULTRABALL], [sprite("lastBallReminder").visible, sprite("lastBallIcon").item]
    end

    def test_dispose_disposes_the_button_and_reminder_graphics
        graphics = %i[@buttonBitmap @lastBallReminderBitmap].map { |name| menu.instance_variable_get(name) }

        menu.dispose

        assert(graphics.all?(&:disposed?))
    end
end
