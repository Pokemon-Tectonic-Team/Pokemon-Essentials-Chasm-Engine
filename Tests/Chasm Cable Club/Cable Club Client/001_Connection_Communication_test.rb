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
end
