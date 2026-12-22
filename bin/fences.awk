# Drops fenced code blocks as GitHub reads them: ``` or ~~~, closed only by the
# same mark, at least as long, with nothing after it. Shared by check-docs and llms-txt.
# Four spaces or more is indented code, not a fence. A fence nested that deep in a list
# is therefore read as text: its links are checked, which is loud, never hidden.
{
    sub(/\r$/, "")
    if (match($0, /^ ? ? ?(```+|~~~+)/)) {
        mark = substr($0, 1, RLENGTH)
        rest = substr($0, RLENGTH + 1)
        sub(/^ */, "", mark)
        if (fence == "") {
            if (mark ~ /^~/ || rest !~ /`/) { fence = mark; next }
        } else if (substr(mark, 1, 1) == substr(fence, 1, 1) && length(mark) >= length(fence) && rest ~ /^[ \t]*$/) {
            fence = ""
            next
        }
    }
    if (fence == "") print
}
