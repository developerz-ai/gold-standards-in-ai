# Fenced code blocks, read strictly. Shared by check-docs and llms-txt.
#
#   awk -f fences.awk FILE               the file without its fenced blocks
#   awk -v lint=1 -f fences.awk FILE...  one line per fence that is not plain to read
#
# Where a fence ends can depend on the list or the HTML around it. Such a fence is
# refused, never guessed: a wrong guess hides a broken link.
function refuse(line, why) { if (lint) printf "%s:%d fence: %s\n", name, line, why }
FNR == 1 {
    if (fence != "") refuse(opened, "never closed")
    fence = prev = ""
    html = 0
    raw = ""
    name = FILENAME
}
{
    sub(/\r$/, "")
    match($0, /^[ \t]*/)
    lead = substr($0, 1, RLENGTH)
    text = substr($0, RLENGTH + 1)

    if (fence != "" && text != "" && substr($0, 1, length(indent)) != indent) {
        refuse(FNR, "this line is inside one and indented less than it")
        fence = ""
    }
    mark = match(text, /^(```+|~~~+)/) ? substr(text, 1, RLENGTH) : ""
    rest = substr(text, length(mark) + 1)

    if (fence != "") {
        if (substr(mark, 1, 1) == substr(fence, 1, 1) && length(mark) >= length(fence) && rest ~ /^[ \t]*$/) {
            if (lead != indent) refuse(FNR, "the closing mark is not under the opening one")
            fence = prev = ""
        }
        next
    }
    if (mark != "" && (mark ~ /^~/ || rest !~ /`/)) {
        if (html || raw != "") refuse(FNR, "opens inside HTML; put a blank line between")
        else if (prev != "" && (lead ~ /\t/ || length(lead) > 3)) refuse(FNR, "indented four or more; put a blank line above it")
        fence = mark
        indent = lead
        opened = FNR
        next
    }
    if (text ~ /^(([-*+]|[0-9]+[.)])[ \t]+)+(```|~~~)/) refuse(FNR, "on the same line as a list marker")
    if (text == "") html = 0
    else if (text ~ /^<[\/A-Za-z]/ && text !~ /^<[A-Za-z][A-Za-z0-9+.-]*:/) html = 1 # <https://…> is a link
    # Raw HTML runs to its own end mark, blank lines included; raw holds that mark.
    low = tolower(text)
    if (raw == "") {
        if (low ~ /^<!--/) raw = "-->"
        else if (text ~ /^<!\[CDATA\[/) raw = "]]>"
        else if (low ~ /^<\?/) raw = "?>"
        else if (low ~ /^<![a-z]/) raw = ">"
        else if (low ~ /^<(pre|script|style|textarea)([ \t>]|$)/) {
            match(low, /^<[a-z]+/)
            raw = "</" substr(low, 2, RLENGTH - 1) ">" # GitHub takes any of the four: stricter here
        }
    }
    if (raw != "" && index(low, raw)) raw = ""
    prev = text
    if (!lint) print
}
END { if (fence != "") refuse(opened, "never closed") }
