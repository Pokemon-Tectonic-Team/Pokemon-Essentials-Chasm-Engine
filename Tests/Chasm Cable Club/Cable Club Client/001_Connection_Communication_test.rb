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

    def test_an_empty_recv_is_the_server_disconnecting
        socket = ReceivedSocket.new("")
        error = socket.stub(:nread, 1) { assert_raises(Connection::Disconnected) { received(Connection.new(socket), 1) } }

        assert_equal "server disconnected", error.message
    end

    def disconnect_message(line)
        assert_raises(Connection::Disconnected) { received(connection_receiving(line), 1) }.message
    end

    def test_a_disconnect_gives_its_reason_then_any_details_on_their_own_lines
        messages = ["disconnect", "disconnect,peer left", "disconnect,invalid party,Eevee,Pikachu"].map { |line| disconnect_message(line) }

        assert_equal ["unknown error", "peer left", "invalid party\nEevee\nPikachu"], messages
    end

    def desync_error(line)
        assert_raises(CableClub::DesyncError) { received(connection_receiving(line), 1) }
    end

    def test_a_desync_from_the_peer_is_raised_as_remote
        error = desync_error("desync,RNG mismatch")

        assert_equal [true, "The other trainer's game desynced: RNG mismatch"], [error.remote, error.message]
    end

    def test_a_desync_without_a_reason_says_so
        assert_equal "The other trainer's game desynced: unknown reason", desync_error("desync").message
    end

    def test_a_record_left_partly_unread_is_a_protocol_error
        connection = connection_receiving("battle,0")

        assert_raises(Connection::ProtocolError) { connection.update(&:sym) }
    end

    def test_a_random_batch_longer_than_its_count_is_a_protocol_error
        assert_raises(Connection::ProtocolError) { received(connection_receiving("random_batch,1,1,5,6"), 1) }
    end

    # What can_send? asks of its socket: whether it became writable, nil if it timed out.
    class WritableSocket
        def initialize(writable) = @writable = writable
        def wait_writable = @writable ? self : nil
    end

    def test_it_can_send_once_its_socket_is_writable
        assert_equal([true, false], [true, false].map { |writable| Connection.new(WritableSocket.new(writable)).can_send? })
    end

    # A record with its one field read.
    def exhausted_record
        record = RecordParser.new("x")
        record.str
        record
    end

    def test_reading_past_the_end_of_a_record_is_a_protocol_error
        errors = %i[str sym int bool].map { |type| assert_raises(Connection::ProtocolError) { exhausted_record.public_send(type) }.message }
        errors << assert_raises(Connection::ProtocolError) { exhausted_record.nil_or(:int) }.message

        assert_equal ["Expected str, got EOL", "Expected sym, got EOL", "Expected int, got EOL",
                      "Expected bool, got EOL", "Expected nil or int, got EOL"], errors
    end

    def test_a_field_of_the_wrong_type_is_a_protocol_error
        errors = %i[int bool].map { |type| assert_raises(Connection::ProtocolError) { RecordParser.new("maybe").public_send(type) }.message }

        assert_equal ["Expected int, got maybe", "Expected bool, got maybe"], errors
    end

    def test_a_bool_reads_true_or_false
        record = RecordParser.new("true,false")

        assert_equal [true, false], [record.bool, record.bool]
    end
end
