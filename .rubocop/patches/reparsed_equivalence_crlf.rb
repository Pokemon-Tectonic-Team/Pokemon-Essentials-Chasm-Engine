# Works around a RuboCop bug, present up to 1.93.0, that drops offenses from the cops verified by
# reparsing (Style/RedundantParentheses, Style/MethodCallWithoutArgsParentheses and others including
# ReparsedEquivalence) on CRLF files, when the offense is inside a def or class. A Windows checkout
# with core.autocrlf is CRLF, so local runs missed offenses CI's LF checkout reports.
#
# Parser's buffer turns CRLF into LF, so node positions and the corrected source count LF
# characters, but raw_source keeps the CRs: the upstream delta came out one short per line, cutting
# the reparsed fragment short so it failed to parse. Measuring against the buffer's source counts
# the same characters on both sides. Delete this file once RuboCop fixes it upstream.
require "rubocop"

module RuboCop
    module Cop
        module ReparsedEquivalence
            private

            def corrected_scope_fragment(scope, corrected)
                delta = corrected.length - processed_source.buffer.source.length
                scope_range = scope.source_range

                corrected[scope_range.begin_pos...(scope_range.end_pos + delta)]
            end
        end
    end
end
