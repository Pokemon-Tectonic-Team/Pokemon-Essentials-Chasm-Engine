# Shows issues as a bulleted list under an "Issues:" header, in one message box.
# Shows nothing when there are none.
def pbMessageIssues(issues)
    return if issues.empty?
    list = issues.map { |issue| "- #{issue}" }.join("\n")
    pbMessage(_INTL("Issues:\n{1}", list))
end
