# Swaps a Settings constant while a test runs, included into every test. A release build changes
# some of them, such as DEV_VERSION, so both values are paths the game runs.
module SettingsOverride
    # Runs the block with Settings::<name> set to value, and puts the original back after
    def with_setting(name, value)
        raise HarnessError, "Settings::#{name} is not defined" unless Settings.const_defined?(name, false)

        original = Settings.const_get(name, false)
        replace_setting(name, value)
        yield
    ensure
        replace_setting(name, original) if Settings.const_defined?(name, false)
    end

    private

    def replace_setting(name, value)
        Settings.send(:remove_const, name)
        Settings.const_set(name, value)
    end
end
