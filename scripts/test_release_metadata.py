"""发布元数据与发布说明生成的单元测试，不涉及任何真实密钥。"""
import tempfile
import unittest
from pathlib import Path

from release_metadata import build_release_notes, resolve


class ReleaseMetadataTests(unittest.TestCase):
    def test_regular_commit_is_not_release(self):
        data = resolve("refs/heads/master", "feat: 优化消息列表")
        self.assertEqual(data["should_release"], "false")
        self.assertEqual(data["release_source"], "none")

    def test_tag_release_defaults_to_draft(self):
        data = resolve("refs/tags/v0.2.0", "chore: 发布")
        self.assertEqual(data["should_release"], "true")
        self.assertEqual(data["version"], "0.2.0")
        self.assertEqual(data["draft"], "true")
        self.assertEqual(data["release_source"], "tag")

    def test_commit_metadata_release(self):
        msg = 'release: 发布 Yunhugram v0.2.0 [release ver="v0.2.0",pre=false,draft=false]\n\n- 新增音视频通话与推流'
        data = resolve("refs/heads/master", msg)
        self.assertEqual(data["should_release"], "true")
        self.assertEqual(data["tag_name"], "v0.2.0")
        self.assertEqual(data["version"], "0.2.0")
        self.assertEqual(data["draft"], "false")
        self.assertEqual(data["prerelease"], "false")
        self.assertEqual(data["release_source"], "commit")
        self.assertEqual(data["release_title"], "release: 发布 Yunhugram v0.2.0")
        self.assertIn("新增音视频通话与推流", data["manual_body"])

    def test_malformed_commit_metadata_raises(self):
        with self.assertRaises(ValueError):
            resolve("refs/heads/master", "chore: [release ver=0.2.0]")

    def test_invalid_manual_tag_is_rejected(self):
        with self.assertRaises(ValueError):
            resolve("refs/heads/main", "", "latest")

    def test_release_notes_uses_version_doc_when_present(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            docs = root / "docs"
            docs.mkdir()
            (docs / "release-0.2.0.md").write_text("# Yunhugram 0.2.0\n\n更新内容", encoding="utf-8")
            notes = build_release_notes(
                version="0.2.0",
                tag_name="v0.2.0",
                manual_body="",
                android_signed=True,
                git_sections="## 提交记录\n\n- abc 测试",
                root=root,
            )
            self.assertIn("# Yunhugram 0.2.0", notes)
            self.assertIn("## 提交记录", notes)
            self.assertNotIn("调试签名", notes)


if __name__ == "__main__":
    unittest.main()
