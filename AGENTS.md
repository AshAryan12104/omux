# Omux repository instructions

Prefix shell commands with `rtk` in this checkout.

## Mobile downloads in releases

Use the [latest published Omnix-App release](https://github.com/bibek200620/Omnix-App/releases/latest) as the source for public mobile downloads from Omux. Fetch the current Omnix-App release when preparing each Omux release and link to the rolling `releases/latest` page. Keep Omux GitHub release assets and checksums scoped to Omux desktop packages and their supporting files. Use the standalone companions in this repository for local builds and CI.

## GitHub Desktop handoff

Leave staging, committing, pushing, and creating or merging pull requests to the user.

- For GitHub Desktop, give the repository or worktree, branch, exact files to select, and separate copy-paste blocks for the commit Summary and Description.
- Include copy-paste `git add` and `git commit` commands scoped to the files changed for the task.
- When a pull request is needed, give the base and compare branches, a copy-ready title and body, and the verification results.
- When the user asks to merge a pull request, verify its current checks and review status, then give the exact `gh pr merge` command and identify any pending requirements.
