require_relative "../../support/test_helper"

class ConnectionCommunicationTest < Minitest::Test
    def test_commas_and_backslashes_survive_a_round_trip
        writer = RecordWriter.new
        fields = ["a,b", "c\\d", "plain", "", "ends\\", ","]
        fields.each { |field| writer.str(field) }
        record = RecordParser.new(writer.line!.chomp)

        assert_equal(fields, fields.map { record.str })
    end

    def test_a_line_is_escaped_as_the_server_escapes_it
        writer = RecordWriter.new
        writer.str("a,b\\c")

        assert_equal "a\\,b\\\\c\n", writer.line!
    end
end
