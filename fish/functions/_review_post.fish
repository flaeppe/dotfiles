# Posts one GitHub PR review from `.review/post.json`. Deterministic and LLM-free: this
# reads and posts, it never decides what a review says. Composing `.review/post.json` --
# from the REVIEW[n] markers, `.review/summary.md` and whatever else `.review/` holds --
# is a session's job; see docs/pr-review.md.
#
#   review post <pr|url> [--dry-run]
#
# `post.json` is `{"event": "APPROVE"|"COMMENT"|"REQUEST_CHANGES", "body": "...",
# "comments": [{"path", "line", "side", "body", "start_line"?}, ...]}`. A comment with
# `start_line` covers `start_line` through `line`; GitHub takes a multi-line comment only
# inside one hunk, so a span running past the end of its starting hunk is clamped to the
# hunk and its comment says where the rest went.
#
# A pull-request URL runs this in the clone `_review_pr_ref` resolves.
#
# A posted review's `post.json` is renamed `post.<UTC timestamp>.json`: with no `post.json`
# left, a second `review post` says when the last one went out and refuses, until a
# re-review composes a new one.
#
# Each comment's `path`+`line` is checked against the PR's own diff, this session's base
# to the commit the review posts on -- the same two revisions GitHub diffs, measured
# locally rather than by fetching the PR's files. That commit is this worktree's HEAD, or
# the PR's current tip once `post.json` names it as `rechecked_head`: a repo that dismisses
# stale approvals ignores a review whose commit is not the tip. Line numbers are the
# reviewed commit's, so a comment on a file the new commits changed is moved into the body
# rather than anchored to a line that may have shifted. GitHub rejects the *entire* review
# if one comment lands outside a diff hunk, so an unanchorable comment is moved into the
# body under its own heading instead -- never dropped, never silently skipped.
#
# `--dry-run` prints exactly what would post and posts nothing.
#
# A posted review is recorded with `me reviews-given record`: each comment's `severity`
# ("blocking", "should-fix" or "nit") is read from post.json there, not here.
#
# Refuses while a marker is still tagged STALE -- see `_review_markers_reapply`. Refuses
# while the PR's head is past the reviewed one, until `post.json` carries that head as
# `rechecked_head`; a merged PR is posted to as COMMENT. Refuses a body that opens with
# "Approve" or "Request changes" under a different event.

if contains -- --help $argv; or contains -- -h $argv
    echo "Usage: review post <pr-number|pr-url> [--dry-run]"
    echo ""
    echo "Posts .review/post.json (event, body, comments[]) as one GitHub PR review."
    echo "A comment with start_line posts as a multi-line comment, start_line through line."
    echo "A posted post.json is renamed post.<UTC timestamp>.json; posting again refuses."
    echo "A comment whose path:line isn't in the PR's diff moves into the body instead"
    echo "of being dropped. --dry-run prints what would post and posts nothing."
    echo "Refuses while the PR's head is past the reviewed one, until post.json"
    echo "names that head as rechecked_head, then posts on that head and folds comments"
    echo "on files the new commits changed into the body. A merged PR is posted to as COMMENT."
    echo "Refuses a body that opens with Approve or Request changes under another event."
    return 0
end

set -l pr
set -l dry_run 0
for arg in $argv
    if test "$arg" = --dry-run
        set dry_run 1
    else if string match -qr '^\d+$' -- $arg
        set pr $arg
    else if string match -qr 'github\.com/[^/]+/[^/]+/pull/\d+' -- $arg
        set -l ref (_review_pr_ref $arg)
        or return 1
        set -l fields (string split \t -- $ref)
        set -l flags
        test $dry_run -eq 1; and set flags --dry-run
        pushd $fields[1] >/dev/null
        _review_post $fields[2] $flags
        set -l result $status
        popd >/dev/null
        return $result
    end
end
if test -z "$pr"
    echo "Usage: review post <pr-number|pr-url> [--dry-run]"
    return 1
end

# Resolve the main checkout rather than the current one, so this runs the same whether
# invoked from the review worktree, the stack worktree, or the main checkout.
set -l common (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
if test -z "$common"
    echo "review post: not inside a git repository"
    return 1
end
set -l root (dirname $common)
set -l review_tree "$root/.worktrees/review/$pr/head"
set -l post_json "$review_tree/.review/post.json"
set -l session_json "$review_tree/.review/session.json"

if not test -d $review_tree
    echo "review post: no review worktree for $pr -- run: review $pr"
    return 1
end
if not test -f $session_json
    echo "review post: no $session_json -- this worktree was never a review session"
    return 1
end

# `review refresh` tags a marker it could not re-find with STALE(...), and leaves a refresh it
# could not finish unapplied: either way a marker's position is unconfirmed, and posting
# would anchor it to code the reviewer has not looked at again.
set -l anchors_json "$review_tree/.review/anchors.json"
if test -f $anchors_json; and test (jq -r .applied $anchors_json) = false
    echo "review post: an unfinished review refresh left markers out of the tree -- run: review refresh $pr"
    return 1
end
set -l stale_markers
for hit in (git -C $review_tree grep -nE --untracked 'REVIEW\[[0-9]+\].*STALE\([0-9a-f]{7}:' -- . ':!.review')
    set -l found (string match -r -- '^(.*?):(\d+):.*REVIEW\[(\d+)\]' $hit)
    set -a stale_markers "REVIEW[$found[4]] $found[2]:$found[3]"
end
if test (count $stale_markers) -gt 0
    echo "review post: "(count $stale_markers)" STALE marker(s) left by review refresh, place each and delete its STALE(...) tag first: "(string join ', ' -- $stale_markers)
    return 1
end
if not test -f $post_json
    set -l posted (path sort -- $review_tree/.review/post.*.json)
    if test (count $posted) -gt 0
        set -l stamp (string replace -r '.*/post\.(.*)\.json$' '$1' -- $posted[-1])
        echo "review post: the last review of $pr was posted at $stamp -- nothing to post until a re-review composes a new $post_json"
        return 1
    end
    echo "review post: no $post_json -- compose it first, then run this"
    return 1
end
if not jq empty $post_json 2>/dev/null
    echo "review post: $post_json is not valid JSON"
    return 1
end

set -l event (jq -r '.event // empty' $post_json)
if not contains -- $event APPROVE COMMENT REQUEST_CHANGES
    echo "review post: .event in $post_json must be APPROVE, COMMENT or REQUEST_CHANGES -- got '$event'"
    return 1
end

set -l draft_body (jq -r '.body // ""' $post_json | string collect)

# A body that opens by naming a verdict ("Approve with comments") is the reviewer's intent;
# posting it under another event hands the author the wrong signal. Only an opening that
# names a verdict is checked -- a body that opens any other way says nothing to contradict.
set -l body_opening (string match -r -i -- '^\W*(approve|request(ed)? changes)' $draft_body)[2]
set -l body_verdict
string match -qi -- approve "$body_opening"; and set body_verdict APPROVE
string match -qri -- '^request' "$body_opening"; and set body_verdict REQUEST_CHANGES
if test -n "$body_verdict"; and test "$body_verdict" != "$event"
    echo "review post: the body opens with a verdict of $body_verdict but .event in $post_json is $event -- make them agree"
    return 1
end
set -l all_comments (jq -c '.comments // [] | .[]' $post_json)
if test -z "$draft_body"; and test (count $all_comments) -eq 0
    echo "review post: empty body and no comments in $post_json -- nothing to post"
    return 1
end

# Only RIGHT is ever valid: a marker sits on the code as it reads after the change, so
# every comment it produces anchors to the new side of the diff. A comment claiming LEFT
# is a compose bug, not a case to handle -- fail loud rather than mis-anchor it.
for comment in $all_comments
    set -l side (printf '%s' $comment | jq -r '.side // "RIGHT"')
    if test "$side" != RIGHT
        set -l path (printf '%s' $comment | jq -r '.path')
        echo "review post: $path has side '$side' in $post_json -- only RIGHT is valid"
        return 1
    end
end

set -l base (jq -r '.merge_base // empty' $session_json)
if test -z "$base"
    echo "review post: $session_json has no merge_base"
    return 1
end
set -l head (git -C $review_tree rev-parse HEAD)

# The remote rather than `gh repo view`: the owner is already in the URL, so reading it
# locally costs no request.
set -l origin (git -C $review_tree remote get-url origin 2>/dev/null)
set -l slug_match (string match -r 'github\.com[:/]([^/]+)/(.+?)(\.git)?$' -- $origin)
if test (count $slug_match) -lt 3
    echo "review post: origin is not a GitHub remote: $origin"
    return 1
end
set -l slug "$slug_match[2]/$slug_match[3]"

# A PR can take new commits, or merge, while its review waits for the word to post: a
# comment the new commits made wrong would post as if still true. A merged PR takes no
# verdict, only a comment.
set -l pr_now (gh pr view $pr --repo $slug --json headRefOid,state --jq '.headRefOid + " " + .state' 2>&1)
if test $status -ne 0
    echo "review post: could not read $slug#$pr's current head, nothing was posted --"
    echo (string join \n -- $pr_now)
    return 1
end
set -l current_head (string split ' ' -- $pr_now)[1]
set -l pr_state (string split ' ' -- $pr_now)[2]
if test "$pr_state" = MERGED; and test "$event" != COMMENT
    echo "review post: $slug#$pr is merged, so this posts as COMMENT, not $event"
    set event COMMENT
end
# `post_head` is the commit the review lands on; `moved_paths` are the files the new commits
# changed since the reviewed `head`, whose reviewed line numbers can no longer be trusted.
set -l post_head $head
set -l moved_paths
if test "$current_head" != "$head"
    git -C $review_tree fetch -q origin $current_head 2>/dev/null
    set moved_paths (git -C $review_tree diff --name-only $head $current_head 2>/dev/null)
    if test "$(jq -r '.rechecked_head // empty' $post_json)" != "$current_head"
        echo "review post: $slug#$pr moved from "(string sub -l 7 -- $head)" (reviewed) to "(string sub -l 7 -- $current_head)", nothing was posted."
        echo "Re-check each comment against: git -C $review_tree diff $head $current_head"
        echo "Drop or reword what the new commits changed, name those comments in your reply,"
        echo "then add \"rechecked_head\": \"$current_head\" to $post_json and run this again."
        echo "The review then posts on "(string sub -l 7 -- $current_head)"; comments on files the new commits touch move into the body."
        echo ""
        echo "Comments on files the new commits touch:"
        set -l touched 0
        for comment in $all_comments
            set -l path (printf '%s' $comment | jq -r '.path')
            if contains -- $path $moved_paths
                echo "  $path:"(printf '%s' $comment | jq -r '.line')"  "(printf '%s' $comment | jq -r '.body' | head -1)
                set touched (math $touched + 1)
            end
        end
        if test $touched -eq 0
            echo "  none"
        end
        return 1
    end
    if not git -C $review_tree cat-file -e "$current_head^{commit}" 2>/dev/null
        echo "review post: could not fetch $current_head into $review_tree, nothing was posted"
        return 1
    end
    set post_head $current_head
end

set -l anchored
set -l orphaned
set -l moved_orphans
for comment in $all_comments
    set -l path (printf '%s' $comment | jq -r '.path')
    set -l line (printf '%s' $comment | jq -r '.line')
    set -l span_start (printf '%s' $comment | jq -r '.start_line // empty')
    set -l body (printf '%s' $comment | jq -r '.body' | string collect)

    # Three lines of context is what GitHub's diff view carries, and a context line takes
    # a comment like a changed one -- a narrower diff would fold valid anchors into the body.
    if contains -- $path $moved_paths
        set -a moved_orphans "- `$path:$line` — "$body
        continue
    end

    set -l ok 0
    set -l anchor_start
    set -l anchor_line $line
    for hunk in (git -C $review_tree diff --unified=3 $base $post_head -- $path | string match -r '^@@ .* @@')
        set -l m (string match -r -- '@@ -\d+,?\d* \+(\d+),?(\d*) @@' $hunk)
        test (count $m) -lt 3; and continue
        set -l new_start $m[2]
        set -l new_count $m[3]
        test -z "$new_count"; and set new_count 1
        test $new_count -gt 0; or continue
        set -l new_end (math "$new_start + $new_count - 1")
        # A span anchors in the hunk its first line is in, clamped to that hunk's end.
        if test -n "$span_start"; and test $span_start -lt $line; and test $span_start -ge $new_start; and test $span_start -le $new_end
            set ok 1
            set anchor_start $span_start
            if test $line -gt $new_end
                set anchor_line $new_end
                set body "$body"\n\n"(This comment covers `$path:$span_start-$line`; GitHub's diff carries only up to line $new_end.)"
            end
            break
        end
        if test $line -ge $new_start; and test $line -le $new_end
            set ok 1
            break
        end
    end
    test "$anchor_start" = "$anchor_line"; and set anchor_start

    if test $ok -eq 1; and test -n "$anchor_start"
        set -a anchored (jq -nc --arg path $path --argjson start_line $anchor_start --argjson line $anchor_line --arg body $body \
            '{path: $path, start_line: $start_line, start_side: "RIGHT", line: $line, side: "RIGHT", body: $body}')
    else if test $ok -eq 1
        set -a anchored (jq -nc --arg path $path --argjson line $anchor_line --arg body $body \
            '{path: $path, line: $line, side: "RIGHT", body: $body}')
    else
        set -a orphaned "- `$path:$line` — "$body
    end
end

set -l body_chunks $draft_body
if test (count $orphaned) -gt 0
    set -a body_chunks "" "" "---" "" "Not on a line this pull request's diff shows:" "" $orphaned
end
if test (count $moved_orphans) -gt 0
    set -a body_chunks "" "" "---" "" "On files changed after the commit these comments were written against, so their line may have moved:" "" $moved_orphans
end
set -l final_body (string join \n -- $body_chunks | string collect)

set -l joined_comments (string join , -- $anchored)
set -l comments_json "[$joined_comments]"

if test $dry_run -eq 1
    echo "review post $pr --dry-run: $event on $slug#$pr at "(string sub -l 7 -- $post_head)
    echo ""
    echo (count $anchored)" inline comment(s):"
    for comment in $anchored
        set -l path (printf '%s' $comment | jq -r '.path')
        set -l line (printf '%s' $comment | jq -r '(.start_line | if . then "\(.)-" else "" end) + "\(.line)"')
        set -l preview (printf '%s' $comment | jq -r '.body' | head -1)
        echo "  $path:$line  $preview"
    end
    if test (count $orphaned) -gt 0
        echo ""
        echo (count $orphaned)" comment(s) moved into the body -- their line isn't in the PR's diff:"
        for line in $orphaned
            echo "  $line"
        end
    end
    if test (count $moved_orphans) -gt 0
        echo ""
        echo (count $moved_orphans)" comment(s) moved into the body -- their file changed after the reviewed commit:"
        for line in $moved_orphans
            echo "  $line"
        end
    end
    echo ""
    echo "--- body ---"
    echo $final_body
    echo "--- end body ---"
    echo ""
    echo "dry run -- nothing posted"
    return 0
end

set -l payload (jq -nc --arg commit_id $post_head --arg event $event --arg body $final_body --argjson comments $comments_json \
    '{commit_id: $commit_id, event: $event, body: $body, comments: $comments}')

set -l result (printf '%s' $payload | gh api --method POST "repos/$slug/pulls/$pr/reviews" --input - --jq '"\(.id) \(.html_url)"' 2>&1)
if test $status -ne 0
    echo "review post: GitHub rejected the review, nothing was posted --"
    echo (string join \n -- $result)
    return 1
end

set -l review_id (string split ' ' -- $result)[1]
set -l review_url (string split ' ' -- $result)[2]
echo "review post: $event posted on $slug#$pr — "(count $anchored)" inline comment(s), "(math (count $orphaned) + (count $moved_orphans))" folded into the body"
echo "  $review_url"

# Every comment of post.json is recorded, the ones folded into the body included. The review is
# already on GitHub, so a failed record warns and does not fail the post.
me reviews-given record --repo $slug --pr $pr --head $post_head --review-id $review_id --post-json $post_json
or echo "review post: the review is posted, but recording it in state/reviews-given.jsonl failed" >&2

mv $post_json (string replace -r '\.json$' "."(date -u +%Y%m%dT%H%M%SZ)".json" -- $post_json)
