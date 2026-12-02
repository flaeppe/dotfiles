# What a worktree's git state says about removing it.
#
#   _wt_verdict <root> <path> <sha> <branch> <base> <upstream> <track>
#
# One tab-separated line: <state> <dirty> <ahead> <behind> <push>
#
# States, in the order they are tested -- the first that holds wins, so a worktree that is
# both merged and dirty reports dirty:
#
#   orphaned  detached and holding commits no ref contains; removing it destroys them
#   dirty     uncommitted files, which exist in this directory and nowhere else
#   stranded  commits on a branch that was never pushed and whose content the base lacks
#   merged    nothing the base branch does not already have, by commit or by content
#   gone      the branch was deleted upstream, which is what a squash merge leaves behind
#   active    work in progress, and on the remote
#
# `upstream` and `track` are passed in rather than read here so a caller listing a hundred
# worktrees can batch one `for-each-ref` across the whole repository instead of forking per
# worktree.
#
# One function rather than a rule in the listing and a second in the remover: the listing
# calling a worktree removable while the remover refuses it is the failure worth designing
# against.

set -l root $argv[1]
set -l path $argv[2]
set -l sha $argv[3]
set -l branch $argv[4]
set -l base $argv[5]
set -l upstream $argv[6]
set -l track $argv[7]

# Left is what the base has and this does not, right is what only this has. Only the right
# side is work: a worktree zero commits ahead holds nothing that would be lost.
set -l counts (string split \t -- (git -C $root rev-list --left-right --count "$base...$sha" 2>/dev/null))
set -l behind $counts[1]
test -z "$behind"; and set behind 0

# A default branch ahead of its remote holds unpushed commits that are its own history, and a
# worktree merged into it would count them as its own work. Anything the local branch of the
# base's name has is therefore not this worktree's to lose. A deleted local default branch
# leaves only the base to compare with.
set -l local_base (string replace -r '^origin/' '' -- $base)
set -l excluded "^$base"
if git -C $root show-ref --verify --quiet "refs/heads/$local_base"
    set -a excluded "^refs/heads/$local_base"
end
set -l ahead (git -C $root rev-list --count $sha $excluded 2>/dev/null)
test -z "$ahead"; and set ahead 0

# Claude Code appends permission grants to .claude/settings.local.json in every tree it
# runs in, so that file differing says nothing about work that would be lost.
set -l dirty (git -C $path status --porcelain -- . ':(exclude).claude/settings.local.json' 2>/dev/null | count)

# Commits a squash merge or a cherry-pick rewrote are ahead of the base by hash and behind
# it by content. A branch is landed when every commit has a patch-equivalent on the base
# (`git cherry`), or when merging it into the base or the local default changes nothing.
# A merge that conflicts is not landed: the branch's lines were edited afterwards, and
# that is the case worth asking about.
set -l isLanded 0
if test -n "$branch"; and test -z "$upstream"; and test $ahead -gt 0
    if test (git -C $root cherry $base $sha 2>/dev/null | string match -r '^\+' | count) -eq 0
        set isLanded 1
    else
        for target in $base refs/heads/$local_base
            git -C $root rev-parse --verify --quiet "$target^{commit}" >/dev/null; or continue
            set -l merged_tree (git -C $root merge-tree --write-tree $target $sha 2>/dev/null | head -n 1)
            test -n "$merged_tree"; or continue
            if test "$merged_tree" = (git -C $root rev-parse "$target^{tree}")
                set isLanded 1
                break
            end
        end
    end
end

set -l push
set -l stranded 0
if test -z "$branch"
    set push -
else if test -z "$upstream"
    # Never pushed at all, so everything past the base exists only in this repository --
    # unless the base already holds its content.
    set push local
    test $isLanded -eq 0; and set stranded $ahead
else if test "$track" = '[gone]'
    set push gone
else if set -l m (string match -r 'ahead (\d+)' -- $track)
    set stranded $m[2]
    set push "↑$m[2]"
else if set -l m (string match -r 'behind (\d+)' -- $track)
    set push "↓$m[2]"
else
    set push ok
end

set -l state active
if test -z "$branch"; and test $ahead -gt 0; and test (git -C $root for-each-ref --contains $sha --count=1 refs/heads refs/remotes | count) -eq 0
    set state orphaned
else if test $dirty -gt 0
    set state dirty
else if test $stranded -gt 0
    set state stranded
else if test $ahead -eq 0; or test $isLanded -eq 1
    set state merged
else if test "$push" = gone
    set state gone
end

printf '%s\t%s\t%s\t%s\t%s\n' $state $dirty $ahead $behind $push
