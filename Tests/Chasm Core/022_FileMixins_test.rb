require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

class FileMixinsTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("filemixins")
        @path = File.join(@dir, "data.bin")
    end

    def teardown
        FileUtils.remove_entry(@dir)
    end

    def test_fputb_and_fgetb_round_trip_a_byte
        File.open(@path, "wb") { |f| f.fputb(0xAB) }

        assert_equal 0xAB, File.open(@path, "rb", &:fgetb)
    end

    def test_fputb_keeps_only_the_low_byte
        File.open(@path, "wb") { |f| f.fputb(0x1AB) }

        assert_equal "\xAB".b, File.binread(@path)
    end

    def test_fgetb_at_the_end_of_the_file_is_zero
        File.binwrite(@path, "")

        assert_equal 0, File.open(@path, "rb", &:fgetb)
    end

    def test_fputw_and_fgetw_round_trip_a_little_endian_word
        File.open(@path, "wb") { |f| f.fputw(0x1234) }

        assert_equal "\x34\x12".b, File.binread(@path)
        assert_equal 0x1234, File.open(@path, "rb", &:fgetw)
    end

    def test_fputdw_and_fgetdw_round_trip_a_little_endian_double_word
        File.open(@path, "wb") { |f| f.fputdw(0x12345678) }

        assert_equal "\x78\x56\x34\x12".b, File.binread(@path)
        assert_equal 0x12345678, File.open(@path, "rb", &:fgetdw)
    end

    def test_fgetsb_sign_extends_the_byte
        File.open(@path, "wb") { |f| f.fputb(0xFF) }

        assert_equal(-1, File.open(@path, "rb", &:fgetsb))
    end

    def test_fgetsb_leaves_a_positive_byte
        File.open(@path, "wb") { |f| f.fputb(0x7F) }

        assert_equal 127, File.open(@path, "rb", &:fgetsb)
    end

    def test_fgetw_reads_only_two_bytes
        File.binwrite(@path, "\x01\x02\x03\x04")

        assert_equal 0x0201, File.open(@path, "rb", &:fgetw)
    end

    def test_fgetdw_reads_only_four_bytes
        File.binwrite(@path, "\x01\x02\x03\x04\x05")

        assert_equal 0x04030201, File.open(@path, "rb", &:fgetdw)
    end

    def test_the_x_reads_seek_to_the_offset_first
        File.binwrite(@path, "\x01\x02\x03\x04\x05\x06\x07\x08")
        reads = File.open(@path, "rb") { |f| [f.xfgetb(2), f.xfgetw(4), f.xfgetdw(4)] }

        assert_equal [0x03, 0x0605, 0x08070605], reads
    end

    # A name table: the first double word is the entry count times 8, then each entry's offset
    # and length, then the names. Entry i sits at byte i * 8, so entry 0 overlaps the header
    # and the usable entries start at 1.
    def write_name_table
        File.open(@path, "wb") do |f|
            f.fputdw(3 << 3)
            f.fputdw(0) # padding up to byte 8
            f.fputdw(24)
            f.fputdw(3)
            f.fputdw(27)
            f.fputdw(3)
            f.write("ValAna")
        end
    end

    def test_get_offset_and_length_read_an_entry
        write_name_table
        entry = File.open(@path, "rb") { |f| [f.getOffset(1), f.getLength(1)] }

        assert_equal [24, 3], entry
    end

    def test_read_name_reads_the_named_bytes
        write_name_table

        assert_equal "Val", File.open(@path, "rb") { |f| f.readName(1) }
        assert_equal "Ana", File.open(@path, "rb") { |f| f.readName(2) }
    end

    def test_an_index_past_the_count_reads_as_empty
        write_name_table
        entry = File.open(@path, "rb") { |f| [f.getOffset(3), f.getLength(3), f.readName(3)] }

        assert_equal [0, 0, ""], entry
    end
end
