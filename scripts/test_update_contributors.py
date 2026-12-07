import unittest

from update_contributors import END, START, render_contributors, replace_table


def pull_request(number, login, user_id, merged_at="2026-01-01T00:00:00Z", kind="User"):
    return {
        "number": number,
        "merged_at": merged_at,
        "user": {"login": login, "id": user_id, "type": kind},
    }


class ContributorTests(unittest.TestCase):
    def test_counts_distinct_merged_prs_per_account_across_pages(self):
        first = pull_request(1, "former-login", 100)
        second = pull_request(2, "contributor", 100, "2026-01-02T00:00:00Z")
        third = pull_request(3, "contributor", 100, "2026-01-03T00:00:00Z")
        newcomer = pull_request(4, "newcomer", 200)
        owner = pull_request(5, "renamed-owner", 999)
        closed = pull_request(6, "unmerged", 300, None)
        bot = pull_request(7, "example[bot]", 400, kind="Bot")
        deleted = {"number": 8, "merged_at": "2026-01-01T00:00:00Z", "user": None}

        table = render_contributors(
            [[third, newcomer, owner], [first, first, second, closed, bot, deleted]],
            excluded_user_id=999,
        )
        self.assertEqual(
            table.splitlines(),
            [
                "| Contributor | Merged PRs |",
                "| --- | ---: |",
                "| Thanks again, [@contributor](https://github.com/contributor)! | 3 |",
                "| Thanks, [@newcomer](https://github.com/newcomer), for your first contribution! | 1 |",
            ],
        )

    def test_empty_history_shows_first_contributor_message(self):
        self.assertEqual(
            render_contributors([[]], excluded_user_id=999),
            "The first community contributor will appear here after their pull request is merged.",
        )

    def test_history_with_only_maintainer_and_bot_shows_first_contributor_message(self):
        maintainer = pull_request(1, "renamed-maintainer", 999)
        bot = pull_request(2, "example[bot]", 400, kind="Bot")
        self.assertEqual(
            render_contributors([[maintainer], [bot]], excluded_user_id=999),
            "The first community contributor will appear here after their pull request is merged.",
        )

    def test_only_the_marked_section_changes_and_reruns_are_idempotent(self):
        before = "# Omux\n\n"
        after = "\n\n## License\n"
        readme = f"{before}{START}\nprevious table\n{END}{after}"
        updated = replace_table(readme, "new table")
        self.assertEqual(updated, f"{before}{START}\n\nnew table\n\n{END}{after}")
        self.assertEqual(replace_table(updated, "new table"), updated)

    def test_missing_duplicate_and_reversed_markers_are_rejected(self):
        for readme in ("# Omux\n", f"{START}\n{START}\n{END}", f"{END}\n{START}"):
            with self.subTest(readme=readme), self.assertRaises(ValueError):
                replace_table(readme, "new table")


if __name__ == "__main__":
    unittest.main()
