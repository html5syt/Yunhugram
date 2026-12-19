"""解析版本 tag 或提交消息中的发布元数据，生成动态发布说明，不输出任何签名密钥内容。"""
import json
import os
import re
import subprocess
from pathlib import Path

TAG = re.compile(r"^v(\d+\.\d+\.\d+)$")
META = re.compile(
    r'\[release\s+ver\s*=\s*"?(v\d+\.\d+\.\d+)"?\s*,\s*pre\s*=\s*(true|false)\s*,\s*draft\s*=\s*(true|false)\]'
)


def resolve(ref: str, message: str, manual: str = "") -> dict[str, str]:
    """不含发布标记的普通提交只执行调试检查，不触发正式发布。"""
    lines = message.splitlines()
    first_line = lines[0].strip() if lines else ""
    manual_tag = manual.strip()
    ref_tag = ref.removeprefix("refs/tags/") if ref.startswith("refs/tags/") else ""

    should_release = False
    tag = ""
    pre = "false"
    draft = "false"
    source = "none"
    title = first_line

    if manual_tag:
        if not TAG.fullmatch(manual_tag):
            raise ValueError("发布 tag 必须为 vX.Y.Z 格式")
        should_release = True
        tag = manual_tag
        source = "manual"
        title = manual_tag
    elif ref_tag:
        if not TAG.fullmatch(ref_tag):
            raise ValueError("发布 tag 必须为 vX.Y.Z 格式")
        should_release = True
        tag = ref_tag
        draft = "true"
        source = "tag"
        title = ref_tag
    else:
        match = META.search(message)
        if match:
            should_release = True
            tag, pre, draft = match.groups()
            source = "commit"
            cleaned_title = META.sub("", first_line).strip()
            title = cleaned_title or tag
        elif "[release" in message:
            raise ValueError(
                '发布标记格式错误，请使用 [release ver="vX.Y.Z",pre=false,draft=false]'
            )

    version_match = TAG.fullmatch(tag) if tag else None
    version = version_match[1] if version_match else ""
    manual_body = META.sub("", "\n".join(lines[1:])).strip() if len(lines) > 1 else ""

    return {
        "should_release": str(should_release).lower(),
        "release": str(should_release).lower(),
        "tag_name": tag,
        "tag": tag,
        "version": version,
        "app_version": tag,
        "prerelease": pre,
        "draft": draft,
        "release_source": source,
        "release_title": title or tag,
        "manual_body": manual_body,
    }


def read_declared_versions(root: Path = Path(".")) -> tuple[str, str]:
    """读取 pubspec.yaml 与 rust/Cargo.toml 中声明的应用版本。"""
    pubspec = (root / "pubspec.yaml").read_text(encoding="utf-8")
    pub_match = re.search(r"^version:\s*(\S+)", pubspec, re.M)
    if not pub_match:
        raise ValueError("未能从 pubspec.yaml 读取版本号")
    pub_version = pub_match[1].split("+")[0]

    cargo = (root / "rust" / "Cargo.toml").read_text(encoding="utf-8")
    pkg_section = re.search(r"\[package\](.*?)(?:\n\[|\Z)", cargo, re.S)
    cargo_match = re.search(r'^version\s*=\s*"([^"]+)"', pkg_section[1] if pkg_section else cargo, re.M)
    if not cargo_match:
        raise ValueError("未能从 rust/Cargo.toml 读取版本号")
    cargo_version = cargo_match[1]
    return pub_version, cargo_version


def collect_git_sections(sha: str, repository: str, server_url: str) -> str:
    """收集上一正式版本 tag 至当前提交之间的改动记录与贡献者名单。"""
    prev = subprocess.run(
        ["git", "describe", "--tags", "--match", "v[0-9]*.[0-9]*.[0-9]*", "--abbrev=0", f"{sha}^"],
        capture_output=True,
        text=True,
        check=False,
    )
    previous_tag = prev.stdout.strip() if prev.returncode == 0 else ""
    rev_range = f"{previous_tag}..{sha}" if previous_tag else sha
    log = subprocess.run(
        ["git", "log", rev_range, "--format=%H%x1f%h%x1f%s%x1f%aN"],
        capture_output=True,
        text=True,
        check=False,
    )
    if log.returncode != 0:
        return ""

    commits: list[str] = []
    contributors: list[str] = []
    seen_authors: set[str] = set()
    for row in log.stdout.splitlines():
        parts = row.split("\x1f", 3)
        if len(parts) != 4:
            continue
        full_sha, short_sha, subject, author = parts
        if repository:
            url = f"{server_url}/{repository}/commit/{full_sha}"
            commits.append(f"- [`{short_sha}`]({url}) {subject} ({author})")
        else:
            commits.append(f"- `{short_sha}` {subject} ({author})")
        key = author.casefold()
        if key not in seen_authors:
            seen_authors.add(key)
            contributors.append(author)

    sections: list[str] = []
    if commits:
        sections.append("## 提交记录\n\n" + "\n".join(commits))
    if contributors:
        sections.append("## 贡献者\n\n" + "\n".join(f"- {name}" for name in contributors))
    return "\n\n".join(sections)


def build_release_notes(
    version: str,
    tag_name: str,
    manual_body: str,
    android_signed: bool,
    git_sections: str,
    root: Path = Path("."),
) -> str:
    """按版本文档、提交说明与提交记录组合本次发布说明。"""
    parts: list[str] = []
    version_doc = root / "docs" / f"release-{version}.md"
    if version_doc.exists():
        doc_text = version_doc.read_text(encoding="utf-8").strip()
        if doc_text:
            parts.append(doc_text)
    elif manual_body:
        parts.append(manual_body)

    if git_sections:
        parts.append(git_sections)

    if not android_signed:
        parts.append("Android 正式安装包将在仓库配置签名密钥后补充，本次未使用调试签名代替。")

    body = "\n\n".join(part for part in parts if part).strip()
    return body or f"# Yunhugram {tag_name}"


def main() -> None:
    message = subprocess.check_output(["git", "log", "-1", "--format=%B"], encoding="utf-8")
    data = resolve(
        os.environ.get("GITHUB_REF", ""),
        message,
        os.environ.get("MANUAL_TAG", ""),
    )
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"], encoding="utf-8").strip()
    data["sha"] = sha
    android_signed = all(
        os.environ.get(key)
        for key in (
            "ANDROID_KEYSTORE_BASE64",
            "ANDROID_KEYSTORE_PASSWORD",
            "ANDROID_KEY_ALIAS",
            "ANDROID_KEY_PASSWORD",
        )
    )
    data["android_signed"] = str(android_signed).lower()

    if data["should_release"] == "true":
        pub_version, cargo_version = read_declared_versions()
        if pub_version != data["version"]:
            raise ValueError(
                f"发布版本 {data['version']} 与 pubspec.yaml 中的 {pub_version} 不一致，已停止发布"
            )
        if cargo_version != data["version"]:
            raise ValueError(
                f"发布版本 {data['version']} 与 rust/Cargo.toml 中的 {cargo_version} 不一致，已停止发布"
            )
        git_sections = collect_git_sections(
            sha,
            os.environ.get("GITHUB_REPOSITORY", ""),
            os.environ.get("GITHUB_SERVER_URL", "https://github.com"),
        )
        notes = build_release_notes(
            version=data["version"],
            tag_name=data["tag_name"],
            manual_body=data["manual_body"],
            android_signed=android_signed,
            git_sections=git_sections,
        )
        notes_path = Path(os.environ.get("RELEASE_NOTES_PATH", "release-notes.md"))
        notes_path.write_text(notes + "\n", encoding="utf-8")

    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as stream:
            for key in (
                "should_release",
                "release",
                "tag_name",
                "tag",
                "version",
                "app_version",
                "sha",
                "prerelease",
                "draft",
                "release_source",
                "android_signed",
            ):
                stream.write(f"{key}={data[key]}\n")
            stream.write("release_title<<__RELEASE_TITLE__\n")
            stream.write(f"{data['release_title']}\n")
            stream.write("__RELEASE_TITLE__\n")

    summary = {k: v for k, v in data.items() if k != "manual_body"}
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == "__main__":
    main()
