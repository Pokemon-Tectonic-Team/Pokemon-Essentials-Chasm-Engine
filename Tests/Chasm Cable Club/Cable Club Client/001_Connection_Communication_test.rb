require_relative "../../support/test_helper"

class ConnectionCommunicationTest < Minitest::Test
    def test_commas_backslashes_and_newlines_survive_a_round_trip
        writer = RecordWriter.new
        fields = ["a,b", "c\\d", "plain", "", "ends\\", ",", "two\nlines", "\n", "back\\nslash", "\\\n"]
        fields.each { |field| writer.str(field) }
        record = RecordParser.new(writer.line!.chomp)

        assert_equal(fields, fields.map { record.str })
    end

    def test_a_line_is_escaped_as_the_server_escapes_it
        writer = RecordWriter.new
        writer.str("a,b\\c\nd")

        assert_equal "a\\,b\\\\c\\nd\n", writer.line!
    end

    # What Connection reads from its socket: everything the server sent, in one recv.
    class ReceivedSocket
        def initialize(data) = @data = data
        def nread = @data.bytesize

        def recv(_max)
            data = @data
            @data = ""
            data
        end
    end

    # The first field of each record the connection hands on, over `updates` updates.
    def received(connection, updates)
        syms = []
        updates.times do
            connection.update do |record|
                syms << record.sym
                record.str until record.empty?
            end
        end
        syms
    end

    def connection_receiving(*lines) = Connection.new(ReceivedSocket.new(lines.map { |line| "#{line}\n" }.join))

    def test_a_random_batch_is_held_not_handed_on
        connection = connection_receiving("random_batch,1,2,5,6", "battle,0")

        assert_equal [:battle], received(connection, 2)
    end

    def test_a_battle_takes_its_random_values_once
        connection = connection_receiving("random_batch,1,2,5,6", "random_batch,1,1,7")
        connection.begin_battle
        received(connection, 2)

        assert_equal [[5, 6, 7], []], [connection.take_random_values, connection.take_random_values]
    end

    # The peer can begin the next battle and ask for its values while this client is still
    # in the lobby.
    def test_random_values_for_the_next_battle_wait_for_it
        connection = connection_receiving("random_batch,2,1,8")
        connection.begin_battle
        received(connection, 1)
        during_battle1 = connection.take_random_values
        connection.begin_battle

        assert_equal [[], [8]], [during_battle1, connection.take_random_values]
    end

    # Such as a batch the peer asked for just before forfeiting.
    def test_random_values_left_over_from_a_battle_are_dropped_by_the_next
        connection = connection_receiving("random_batch,1,1,5")
        connection.begin_battle
        received(connection, 1)
        connection.begin_battle

        assert_equal [], connection.take_random_values
    end

    def test_each_battle_begun_takes_the_next_number
        connection = connection_receiving
        numbers = Array.new(2) do
            connection.begin_battle
            connection.battle_number
        end

        assert_equal [1, 2], numbers
    end
end
