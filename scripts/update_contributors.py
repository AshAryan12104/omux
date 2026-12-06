"""Refresh the contributor table from paginated GitHub pull request data."""

import argparse
from collections import Counter
import json
from pathlib import Path
import re


START = "<!-- CONTRIBUTORS:START -->"
END = "<!-- CONTRIBUTORS:END -->"
LOGIN = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]{0,38}")


def render_contributors(pages, excluded_user_id):
    counts = Counter()
    latest_logins = {}
    counted_prs = set()

    for page in pages:
        for pr in page:
            author = pr["user"]
            merged_at = pr["merged_at"]
            number = pr["number"]
            if not merged_at or not author or author["type"] != "User":
                continue

            user_id = author["id"]
            login = author["login"]
            if user_id == excluded_user_id or login == "ghost" or number in counted_prs:
                continue
            if not LOGIN.fullmatch(login):
                raise ValueError(f"Invalid GitHub login for PR #{number}")

            counted_prs.add(number)
            counts[user_id] += 1
            latest_logins[user_id] = max(
                latest_logins.get(user_id, ("", "")), (merged_at, login)
            )

    if not counts:
        return "The first community contributor will appear here after their pull request is merged."

    lines = ["| Contributor | Merged PRs |", "| --- | ---: |"]
    for user_id in sorted(counts, key=lambda user_id: latest_logins[user_id][1].lower()):
        login = latest_logins[user_id][1]
        mention = f"[@{login}](https://github.com/{login})"
        count = counts[user_id]
        thanks = (
            f"Thanks, {mention}, for your first contribution!"
            if count == 1
            else f"Thanks again, {mention}!"
        )
        lines.append(f"| {thanks} | {count} |")

    return "\n".join(lines)


def replace_table(readme, table):
    if readme.count(START) != 1 or readme.count(END) != 1:
        raise ValueError("README must contain exactly one pair of contributor markers")
    before, start, rest = readme.partition(START)
    _, end, after = rest.partition(END)
    if not end:
        raise ValueError("README contributor markers are out of order")
    return f"{before}{start}\n\n{table}\n\n{end}{after}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pull_requests", type=Path, help="Output of gh api --paginate --slurp")
    parser.add_argument("readme", type=Path)
    parser.add_argument("--exclude-user-id", required=True, type=int)
    args = parser.parse_args()

    with args.pull_requests.open(encoding="utf-8") as data:
        table = render_contributors(json.load(data), args.exclude_user_id)
    readme = args.readme.read_bytes().decode("utf-8")
    updated = replace_table(readme, table)
    if updated != readme:
        args.readme.write_bytes(updated.encode("utf-8"))


if __name__ == "__main__":
    main()
