import unittest
from unittest.mock import patch

import sync


class MirrorDiscoveryTests(unittest.TestCase):
    def test_discovers_all_pages_and_checks_account(self):
        page = [{"owner": {"login": "miklyx"}, "name": str(i)} for i in range(100)]
        last_page = [{"owner": {"login": "miklyx"}, "name": "last"}]
        with patch.object(sync, "request", side_effect=[{"login": "miklyx"}, page, last_page]):
            self.assertEqual(len(list(sync.github_repositories("token"))), 101)
        with patch.object(sync, "request", return_value={"login": "someone-else"}):
            with self.assertRaisesRegex(RuntimeError, "expected account"):
                list(sync.github_repositories("token"))

    def test_creates_private_pull_mirror_and_requests_lfs(self):
        repository = {"name": "example", "owner": {"login": "miklyx"}}
        with patch.object(sync, "github_repositories", return_value=[repository]):
            with patch.object(sync, "request", side_effect=[None, {}, {}]) as request:
                sync.sync("github-token", "gitea-token")
        payload = request.call_args_list[1].args[2]
        self.assertTrue(payload["mirror"])
        self.assertTrue(payload["private"])
        self.assertTrue(payload["lfs"])
        self.assertEqual(payload["clone_addr"], "https://github.com/miklyx/example.git")

    def test_rejects_existing_repository_with_different_source(self):
        repository = {"name": "example", "owner": {"login": "miklyx"}}
        existing = {
            "mirror": True,
            "private": True,
            "original_url": "https://github.com/other/example.git",
        }
        with patch.object(sync, "github_repositories", return_value=[repository]):
            with patch.object(sync, "request", return_value=existing):
                with self.assertRaisesRegex(RuntimeError, "Some repositories"):
                    sync.sync("github-token", "gitea-token")

    def test_updates_credentials_on_existing_private_mirror(self):
        repository = {"name": "example", "owner": {"login": "miklyx"}}
        existing = {
            "mirror": True,
            "private": True,
            "original_url": "https://github.com/miklyx/example.git",
        }
        with patch.object(sync, "github_repositories", return_value=[repository]):
            with patch.object(sync, "request", side_effect=[existing, {}]) as request:
                sync.sync("new-github-token", "gitea-token")
        self.assertEqual(request.call_args.kwargs["method"], "PATCH")
        self.assertEqual(request.call_args.args[2]["mirror_password"], "new-github-token")
        self.assertFalse(request.call_args.args[2]["enable_prune"])


if __name__ == "__main__":
    unittest.main()
