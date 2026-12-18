# Swaps a settings constant while a test runs, included into every test. A release build changes
# some of them, such as DEV_VERSION, so both values are paths the game runs.
module SettingsOverride
    # Runs the block with <owner>::<name> set to value, and puts the original back after. The
    # owner is Settings unless a plugin keeps its own settings module, such as CableClub.
    def with_setting(name, value, owner: Settings)
        raise HarnessError, "#{owner}::#{name} is not defined" unless owner.const_defined?(name, false)

        original = owner.const_get(name, false)
        replace_setting(owner, name, value)
        yield
    ensure
        replace_setting(owner, name, original) if owner.const_defined?(name, false)
    end

    private

    def replace_setting(owner, name, value)
        owner.send(:remove_const, name)
        owner.const_set(name, value)
    end
end
