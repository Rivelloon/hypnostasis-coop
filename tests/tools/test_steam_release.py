"""Offline release tests. No token, Steam installation or network access."""
from io import BytesIO
import unittest
from unittest.mock import patch

from tools import steam_release as release


DATA = {release.ZIP: b"example zip", release.INFO: b"{}"}
COMMIT = "a" * 40


class FakeGitHub:
    def __init__(self):
        self.releases = []
        self.refs = []
        self.head = COMMIT
        self.corrupt = False
        self.published = []

    def pages(self, path):
        assert path == "releases"
        return self.releases

    def tags(self):
        return self.refs

    def current(self, commit):
        return self.head == commit

    def request(self, path, method="GET", data=None):
        if path == "releases" and method == "POST":
            assert data["draft"] and data["target_commitish"] == COMMIT
            item = dict(data, id=len(self.releases) + 1, html_url="mock", assets=[])
            self.releases.append(item)
            return item
        item = self.releases[-1]
        base = f"releases/{item['id']}"
        if method == "POST":
            assert item["draft"] and path.startswith(base + "/assets?name=")
            name = path.split("=")[1]
            item["assets"].append(dict(name=name, size=len(data), state="uploaded",
                                       digest="sha256:" + release.sha(b"bad" if self.corrupt else data)))
            return
        assert path == base
        if method == "PATCH":
            assert data == dict(draft=False, prerelease=False, make_latest="true")
            assert item["draft"] and len(item["assets"]) == 2
            item.update(data)
            for asset in item["assets"]:
                asset["browser_download_url"] = (
                    f"https://github.com/{release.REPO}/releases/download/{item['tag_name']}/{asset['name']}")
            self.published.append(item["tag_name"])
        return item


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        output = patch("builtins.print")
        output.start()
        self.addCleanup(output.stop)
        self.api = FakeGitHub()
        self.build = self.mock("build", return_value=DATA)
        self.mock("floor", return_value=(1, 0, 22))
        self.download = self.mock("urllib.request.urlopen", side_effect=lambda url, timeout:
                                  BytesIO(DATA[url.rsplit("/", 1)[1]]))

    def mock(self, target, **kwargs):
        patcher = patch("tools.steam_release." + target, **kwargs)
        self.addCleanup(patcher.stop)
        return patcher.start()

    def run_ci(self, fingerprint="one"):
        release.publish(self.api, COMMIT, fingerprint)

    def test_pagination(self):
        api = release.GitHub("mock")
        with patch.object(api, "request", side_effect=[[{"name": "old"}] * 100, [{"name": "last"}]]):
            self.assertEqual(api.tags()[-1], "last")

    def test_versions_include_drafts_prereleases_and_tags(self):
        rows = [dict(tag_name="coop-v1.0.99", draft=True, prerelease=False),
                dict(tag_name="coop-v1.0.100", draft=False, prerelease=True)]
        self.assertEqual(release.plan(rows, ["coop-v1.0.9", "other"], "x", (1, 0, 22))[0], "1.0.101")
        self.assertEqual(release.plan(rows, ["coop-v1.1.1"], "x", (1, 0, 22))[0], "1.1.2")
        self.assertEqual(release.plan(rows, [], "x", (2, 0, 0))[0], "2.0.0")

    def test_retry_and_docs_skip_but_changed_bundle_publishes(self):
        self.run_ci()
        self.run_ci()
        self.build.assert_called_once_with("1.0.22")
        self.assertEqual(self.download.call_count, 4)
        self.run_ci("two")
        self.assertEqual(self.api.published, ["coop-v1.0.22", "coop-v1.0.23"])

    def test_bad_upload_leaves_draft_then_retry_uses_new_version(self):
        self.api.corrupt = True
        with self.assertRaisesRegex(RuntimeError, "Upload mismatch"):
            self.run_ci()
        self.api.corrupt = False
        self.run_ci()
        self.assertTrue(self.api.releases[0]["draft"])
        self.assertEqual(self.api.published, ["coop-v1.0.23"])

    def test_failed_build_does_not_create_release(self):
        self.build.side_effect = RuntimeError("compile")
        with self.assertRaisesRegex(RuntimeError, "compile"):
            self.run_ci()
        self.assertFalse(self.api.releases)

    def test_stale_jobs_never_publish(self):
        for checks in ([False], [True, False], [True, True, False]):
            with patch.object(self.api, "current", side_effect=checks):
                if len(checks) == 3:
                    with self.assertRaisesRegex(RuntimeError, "main moved"):
                        self.run_ci()
                else:
                    self.run_ci()
            self.assertFalse(self.api.published)

    def test_tag_race_keeps_draft(self):
        with patch.object(self.api, "tags", side_effect=[[], ["coop-v1.0.22"]]):
            with self.assertRaisesRegex(RuntimeError, "Tag occupied"):
                self.run_ci()
        self.assertFalse(self.api.published)

    def test_failed_public_check_is_retried_without_new_release(self):
        with patch("tools.steam_release.urllib.request.urlopen", return_value=BytesIO(b"wrong")):
            with self.assertRaisesRegex(RuntimeError, "Public download mismatch"):
                self.run_ci()
        self.run_ci()
        self.assertEqual(len(self.api.releases), 1)

    def test_wrong_public_url_is_rejected_before_downloading(self):
        self.run_ci()
        self.api.releases[0]["assets"][0]["browser_download_url"] = "https://wrong.invalid/"
        self.download.reset_mock()
        with self.assertRaisesRegex(RuntimeError, "Unexpected updater URL"):
            self.run_ci()
        self.download.assert_not_called()

    def test_missing_asset_is_rejected(self):
        with self.assertRaisesRegex(RuntimeError, "Missing/extra"):
            release.check_assets({"assets": []})
