module RuboCop
    module Cop
        module Chasm
            # Keeps each roll on the right generator. Battle rolls must come from the battle's random
            # source (pbRandom, pbRandomSample), so a VS Recorder replay and both Cable Club clients
            # roll the same; this flags `sample`, `shuffle` and `shuffle!` on a receiver, and `rand`,
            # `srand` and `Random.new` on Kernel or Random.
            #
            # Two contexts are the other way round, and allow Ruby's generator:
            # - autoTesting: the branch an `if` takes when its condition reads `autoTesting`.
            # - The AI. Every battler's choices are recorded and replay skips the AI, so an AI roll
            #   taken from the battle's source would be missing on replay and shift every later
            #   roll; there pbRandom and pbRandomSample are flagged instead. AI code is a file
            #   matching AIInclude, a method named in AIMethods (the AI hooks moves inherit, such
            #   as getEffectScore), or the branch an `if` takes when its condition reads one of
            #   AIFlags (the aiCheck parameter shared battle code takes). Procs pushed onto a
            #   BattleEffectHooks instance variable (a boss's @beginTurn, say) run as battle
            #   effects, so they count as battle code.
            #
            # Any other call meant to stay off the battle's source gets an inline disable with the
            # reason.
            #
            #     # bad
            #     numHits = hitChances.sample
            #     damage = rand(85..100)
            #
            #     # good
            #     numHits = user.battle.pbRandomSample(hitChances)
            #     damage = 85 + @battle.pbRandom(16)
            #     chosenType = validTypes.sample if battle.autoTesting
            class RawRandom < Base
                include PathUtil

                MSG = "Use the battle's random source (pbRandom, pbRandomSample), not `%<method>s`, so recorded and online battles roll the same.".freeze
                AI_MSG = "AI rolls must stay off the battle's random source, since replay skips the AI; use pbAIRandom, not `%<method>s`.".freeze
                COLLECTION_METHODS = %i[sample shuffle shuffle!].freeze
                GENERATOR_METHODS = %i[rand srand].freeze
                SOURCE_METHODS = %i[pbRandom pbRandomSample].freeze
                RESTRICT_ON_SEND = (COLLECTION_METHODS + GENERATOR_METHODS + SOURCE_METHODS + [:new]).freeze

                def on_send(node)
                    if SOURCE_METHODS.include?(node.method_name)
                        add_offense(node.loc.selector, message: format(AI_MSG, method: node.method_name)) if ai_code?(node)
                    elsif raw_random?(node) && !ai_code?(node) && !auto_testing_branch?(node)
                        add_offense(node.loc.selector, message: format(MSG, method: offense_name(node)))
                    end
                end
                alias on_csend on_send

                private

                def raw_random?(node)
                    return !node.receiver.nil? if COLLECTION_METHODS.include?(node.method_name)
                    return ruby_generator?(node.receiver, allow_none: true) if GENERATOR_METHODS.include?(node.method_name)

                    ruby_generator?(node.receiver, allow_none: false, only: :Random)
                end

                # No receiver (Kernel's), or the top-level Kernel or Random constant.
                def ruby_generator?(receiver, allow_none:, only: nil)
                    return allow_none if receiver.nil?
                    return false unless receiver.const_type? && (receiver.namespace.nil? || receiver.namespace.cbase_type?)

                    only ? receiver.short_name == only : %i[Kernel Random].include?(receiver.short_name)
                end

                def offense_name(node)
                    node.method?(:new) ? "Random.new" : node.method_name.to_s
                end

                def ai_code?(node)
                    return false unless ai_file? || ai_method?(node) || true_branch?(node) { |condition| ai_flag?(condition) }

                    node.each_ancestor(:block).none? { |block| effect_hook?(block) }
                end

                def ai_method?(node)
                    definition = node.each_ancestor(:def, :defs).first
                    !definition.nil? && Array(cop_config["AIMethods"]).include?(definition.method_name.to_s)
                end

                # A local variable or receiverless call named in AIFlags.
                def ai_flag?(condition)
                    flags = Array(cop_config["AIFlags"])
                    reads?(condition) do |part|
                        (part.lvar_type? && flags.include?(part.children.first.to_s)) ||
                            (part.send_type? && part.receiver.nil? && !part.arguments? && flags.include?(part.method_name.to_s))
                    end
                end

                def ai_file?
                    return @ai_file if defined?(@ai_file)

                    path = processed_source.file_path
                    @ai_file = Array(cop_config["AIInclude"]).any? { |pattern| match_path?(pattern, path) }
                end

                # `@beginTurn.push(proc { ... })`, or with `<<`, `lambda` or `do ... end`.
                def effect_hook?(block)
                    return false unless %i[proc lambda].include?(block.method_name) && block.send_node.receiver.nil?

                    push = block.parent
                    return false unless push&.send_type? && %i[push <<].include?(push.method_name) && push.arguments.include?(block)

                    hook = push.receiver
                    hook&.ivar_type? && Array(cop_config["BattleEffectHooks"]).include?(hook.children.first.to_s)
                end

                def auto_testing_branch?(node)
                    true_branch?(node) { |condition| auto_testing?(condition) }
                end

                # Whether node is in the branch an `if`, `unless` or ternary takes when the block
                # holds for its condition. Parser stores every one as (if condition truthy falsy).
                def true_branch?(node)
                    child = node
                    node.each_ancestor do |ancestor|
                        return true if ancestor.if_type? && ancestor.children[1].equal?(child) && yield(ancestor.condition)

                        child = ancestor
                    end
                    false
                end

                # `x.autoTesting` or `@autoTesting`.
                def auto_testing?(condition)
                    reads?(condition) do |part|
                        (part.ivar_type? && part.children.first == :@autoTesting) ||
                            (part.call_type? && part.method?(:autoTesting) && !part.arguments?)
                    end
                end

                # Whether the block holds for condition, or for either side of an `&&` in it, since
                # then the condition being true means that part is too.
                def reads?(condition, &matches)
                    condition = condition.children.first while condition.begin_type? && condition.children.one?
                    return condition.children.any? { |side| reads?(side, &matches) } if condition.and_type?

                    matches.call(condition)
                end
            end
        end
    end
end
