require_relative "../support/test_helper"

class DeprecationTestSubject
    def greet(name)
        return "hi #{name}"
    end

    deprecated_method_alias :hello, :greet, removal_in: "20"
end

class DeprecationTest < Minitest::Test
    def test_warn_names_the_method
        lines = []
        Deprecation.stub(:echoln, ->(text) { lines.push(text) }) { Deprecation.warn_method("pbOld") }

        assert_equal ["WARN: usage of deprecated method \"pbOld\" or its alias."], lines
    end

    def test_warn_adds_the_removal_version_and_alternative
        lines = []
        Deprecation.stub(:echoln, ->(text) { lines.push(text) }) { Deprecation.warn_method("pbOld", "20", "pbNew") }

        assert_equal ["WARN: usage of deprecated method \"pbOld\" or its alias.\n" \
                      "The method is slated to be removed in Essentials 20.\nUse \"pbNew\" instead."], lines
    end

    def test_a_deprecated_alias_warns_and_delegates
        warnings = []

        Deprecation.stub(:warn_method, ->(*args) { warnings.push(args) }) do
            assert_equal "hi Val", DeprecationTestSubject.new.hello("Val")
        end

        assert_equal [["DeprecationTestSubject#hello", "20", "DeprecationTestSubject#greet"]], warnings
    end

    def test_aliasing_a_missing_method_raises
        error = assert_raises(ArgumentError) do
            Class.new do
                def present = :ok
                deprecated_method_alias :absent, :missing
            end
        end

        assert_match(/does not have method missing defined/, error.message)
    end

    def test_the_alias_arguments_are_validated
        assert_raises(ArgumentError) do
            Class.new do
                def present = :ok
                deprecated_method_alias :absent, :present, removal_in: 20
            end
        end
    end
end
