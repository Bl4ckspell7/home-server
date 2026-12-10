#!/bin/sh
# Managed by Ansible (roles/services/forgejo-runner).
#
# Each pin bump in a workflow pulls a new image into the runner's dind and
# leaves the old one there for good. Keep the most recently pulled image of
# each repository, normally the current pin, and remove the rest. Pull time,
# not build time: some images carry a fixed build date. The runner does not
# pull an image it already has, so a pin that is not the latest pull of its
# repository (two pins, a rollback, an open update PR) is pulled again after a
# cleanup.
set -eu

d() {
    docker exec -e DOCKER_HOST=unix:///sock/docker.sock forgejo-runner-dind docker "$@"
}

# A running job: its image must not go away between pull and container start.
# Jobs time out after 1 h (config.yml), so an older container is a leftover of
# a killed runner and must not block the cleanup for good.
busy() {
    cutoff=$(date -u -d '-3 hours' '+%Y-%m-%d %H:%M:%S')
    d ps --format '{{.CreatedAt}}' |
        LC_ALL=C.UTF-8 awk -v cutoff="$cutoff" '$0 >= cutoff { n++ } END { exit (n == 0) }'
}

# Also covers a catch-up run at boot, before dind's daemon is up.
waited=0
until d info >/dev/null 2>&1 && ! busy; do
    if [ "$waited" -ge 60 ]; then
        echo "dind unreachable or busy for an hour, skipping this run" >&2
        exit 1
    fi
    sleep 60
    waited=$((waited + 1))
done

# The classic image store keeps no pull time and counts digest-only pins as
# dangling, so the prune below would delete them.
info=$(d info --format '{{json .DriverStatus}}') || {
    echo "dind unreachable" >&2
    exit 1
}
case $info in
*io.containerd.snapshotter*) ;;
*)
    echo "dind does not use the containerd image store, not pruning" >&2
    exit 1
    ;;
esac

d image prune --force >/dev/null

ids=$(d image ls --quiet --no-trunc)
[ -n "$ids" ] || exit 0
# One line per repository reference: pull time, repo@digest, image ID.
# shellcheck disable=SC2086 # one image ID per word
refs=$(d image inspect --format \
    '{{range .RepoDigests}}{{$.Metadata.LastTagTime}}{{"\t"}}{{.}}{{"\t"}}{{$.ID}}{{"\n"}}{{end}}' \
    $ids)
if printf '%s\n' "$refs" | grep -q '^0001-'; then
    echo "an image has no pull time, not pruning" >&2
    exit 1
fi
# Newest first (UTC, so byte order is time order). Per repository, keep the
# image on its first line and list each reference of its other images once.
# Removing a reference instead of an image ID leaves an image another
# repository still names.
victims=$(printf '%s\n' "$refs" | LC_ALL=C.UTF-8 sort -r |
    awk -F '\t' 'NF == 3 {
        repo = $2
        sub(/@.*/, "", repo)
        if (!(repo in keep)) keep[repo] = $3
        else if ($3 != keep[repo] && !seen[$2]++) print $2
    }')

removed=0
skipped=0
failed=0
for ref in $victims; do
    if busy; then
        echo "a job started, leaving the rest for the next run"
        break
    fi
    if out=$(d image rm "$ref" 2>&1); then
        removed=$((removed + 1))
    elif printf '%s' "$out" | grep -q conflict; then
        # Still used by a container.
        skipped=$((skipped + 1))
    else
        printf '%s\n' "$out" >&2
        failed=$((failed + 1))
    fi
done

echo "removed $removed superseded image reference(s), skipped $skipped, failed $failed"
[ "$failed" -eq 0 ]
