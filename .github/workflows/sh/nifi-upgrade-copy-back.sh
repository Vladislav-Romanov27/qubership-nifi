#!/bin/bash
# Copies the copy of the repository that the agent changed back to the workspace, without .git, and gives the files
# to the runner user. Logs symbolic link paths outside .git after checking them for workflow secrets.
#
# rsync skips symlinks, devices, and special files, such as FIFOs and sockets. The upgrade needs none of them, and
# skipping symlinks also covers one that appears after the check. The options follow -a, which turns all three on.
#
# .git is not copied, because the next steps run git as the runner user, and a .git/config or a hook that the agent
# wrote, such as core.fsmonitor or core.hooksPath, would run code as that user.
#
# Environment:
#   AGENT_USER        user that ran the agent, nifi-agent by default
#   AGENT_HOME        home directory of AGENT_USER, /home/AGENT_USER by default
#   GITHUB_WORKSPACE  workspace to copy to, the current directory by default

set -euo pipefail

AGENT_USER="${AGENT_USER:-nifi-agent}"
AGENT_HOME="${AGENT_HOME:-/home/$AGENT_USER}"
WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"

main() {
    local links path

    if ! links=$(sudo find "$AGENT_HOME/repo" -path '*/.git' -prune -o -type l -print 2>/dev/null); then
        echo "::error::Cannot list symbolic links in the agent's working copy."
        return 1
    fi
    if [ -n "$links" ]; then
        if bash "$(dirname "${BASH_SOURCE[0]}")/nifi-upgrade-check-secret.sh" --check-link-paths <<<"$links"; then
            while IFS= read -r path; do
                printf 'Skipping symbolic link %q\n' "$path"
            done <<<"$links"
        else
            echo "::warning::Symbolic links will be skipped. Their paths did not pass the secret check."
        fi
    fi
    # rsync can print the paths it skips, so keep its output out of the log.
    local rsync_status=0
    sudo rsync -a --no-links --no-specials --no-devices --delete --exclude=.git "$AGENT_HOME/repo/" "$WORKSPACE/" \
        >/dev/null 2>&1 || rsync_status=$?
    if [ "$rsync_status" -ne 0 ]; then
        echo "::error::rsync failed with exit status $rsync_status."
        return "$rsync_status"
    fi
    sudo chown -R "$(id -u):$(id -g)" "$WORKSPACE"
}

main "$@"
