# Covers RecordWriter escaping against RecordParser (001_Connection_Communication.rb).
require_relative "test_helper"

class RecordEscapingTest < Minitest::Test
    def test_commas_and_backslashes_survive_a_round_trip
        writer = RecordWriter.new
        fields = ["a,b", "c\\d", "plain", "", "ends\\", ","]
        fields.each { |f| writer.str(f) }
        record = RecordParser.new(writer.line!.chomp)

        assert_equal(fields, fields.map { record.str })
    end

    def test_line_matches_the_server_s_escaping
        writer = RecordWriter.new
        writer.str("a,b\\c")

        assert_equal "a\\,b\\\\c\n", writer.line!
    end
end
