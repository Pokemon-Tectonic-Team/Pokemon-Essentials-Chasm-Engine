require_relative "../support/test_helper"

class ValidationTest < Minitest::Test
    def test_a_matching_class_passes
        assert_nil validate(42 => Integer)
    end

    def test_any_class_in_an_array_passes
        assert_nil validate("text" => [Integer, String])
    end

    def test_responding_to_a_symbol_passes
        assert_nil validate("text" => :to_s)
    end

    def test_a_wrong_class_raises_with_both_classes_named
        error = assert_raises(ArgumentError) { validate(42 => String) }

        assert_equal "Invalid argument passed to method.\r\nExpected 42 to be a String, but got Integer.", error.message
    end

    def test_no_class_in_the_array_matching_raises
        error = assert_raises(ArgumentError) { validate(42 => [String, Float]) }

        assert_match(/Expected 42 to be one of \[String, Float\], but got Integer\./, error.message)
    end

    def test_not_responding_to_the_symbol_raises
        error = assert_raises(ArgumentError) { validate(42 => :each) }

        assert_match(/Expected 42 to respond to each\./, error.message)
    end

    def test_a_non_hash_argument_raises
        error = assert_raises(ArgumentError) { validate([42, Integer]) }

        assert_equal "Non-hash argument [42, Integer] passed into validate.", error.message
    end

    def test_every_failing_pair_is_reported
        error = assert_raises(ArgumentError) { validate(42 => String, "text" => Integer) }

        assert_equal "Invalid argument passed to method.\r\nExpected 42 to be a String, but got Integer.\r\n" \
                     "Expected \"text\" to be a Integer, but got String.", error.message
    end
end
