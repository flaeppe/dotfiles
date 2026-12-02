# The PR argument `review` and `review skim` accept: a bare number, meaning a PR in
# the current repository, or a full GitHub pull-request URL, meaning one in whatever
# repository the URL names -- pasted straight out of a browser tab or a Slack link,
# own PRs included.
#
#   _review_pr_ref <ref>
#
# A bare number is echoed back unchanged. A URL is resolved to the clone its repository
# lives in -- a sibling of the current repository (the flat-workspace layout `wt` and the
# org-wide PR list already assume), else under $REVIEW_CLONE_ROOT -- and echoes
# "<clone>\t<number>" instead, so the caller can re-run itself there rather than
# operating git commands against the wrong repository.

set -l ref $argv[1]
if string match -qr '^\d+$' -- $ref
    printf '%s\n' $ref
    return 0
end

set -l parts (string match -r 'github\.com/[^/]+/([^/]+)/pull/(\d+)' -- $ref)
if test -z "$parts"
    echo "review: '$ref' is not a PR number or a pull-request URL; see review --help" >&2
    return 1
end
set -l repo $parts[2]
set -l number $parts[3]

# The clone is a sibling of the current repository when there is one; otherwise it lives
# under $REVIEW_CLONE_ROOT, which makes the URL work from any directory, a repository-less
# one included.
set -l candidates
set -l common (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
if test -n "$common"
    set -a candidates (dirname (dirname $common))"/$repo"
end
if test -n "$REVIEW_CLONE_ROOT"
    set -a candidates "$REVIEW_CLONE_ROOT/$repo"
end
if test (count $candidates) -eq 0
    echo "review: not inside a git repository, and REVIEW_CLONE_ROOT is not set" >&2
    return 1
end
for clone in $candidates
    if test -d $clone
        printf '%s\t%s\n' $clone $number
        return 0
    end
end
echo "review: no local clone of $repo at "(string join ' or ' -- $candidates) >&2
return 1
