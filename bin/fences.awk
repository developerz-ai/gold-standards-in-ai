# Drops fenced code blocks as GitHub reads them. Shared by check-docs and llms-txt.
# A fence is ``` or ~~~, indented at most three spaces from the list item that holds
# it. It ends at the same mark, at least as long, with nothing after it, or where its
# list item ends.
{
    sub(/\r$/, "")
    match($0, /^ */)
    indent = RLENGTH
    text = substr($0, indent + 1)

    if (fence != "" && text != "" && indent < base) fence = ""
    if (fence != "") {
        if (indent - base <= 3 && match(text, /^(```+|~~~+)/) &&
            substr(text, 1, 1) == substr(fence, 1, 1) && RLENGTH >= length(fence) &&
            substr(text, RLENGTH + 1) ~ /^[ \t]*$/) fence = ""
        next
    }

    # item[1..depth]: the column where each open list item's content starts
    if (text != "") while (depth > 0 && indent < item[depth]) depth--
    base = depth > 0 ? item[depth] : 0
    while (indent - base <= 3 && match(text, /^([-*+]|[0-9]+[.)]) +/)) {
        gap = RLENGTH
        match(text, /^[^ ]+/)
        if (gap - RLENGTH > 4) gap = RLENGTH + 1 # five spaces: the rest is indented code
        item[++depth] = base = indent + gap
        text = substr(text, gap + 1)
        match(text, /^ */)
        indent = base + RLENGTH
        text = substr(text, RLENGTH + 1)
    }
    if (indent - base <= 3 && match(text, /^(```+|~~~+)/) &&
        (text ~ /^~/ || substr(text, RLENGTH + 1) !~ /`/)) {
        fence = substr(text, 1, RLENGTH)
        next
    }
    print
}
