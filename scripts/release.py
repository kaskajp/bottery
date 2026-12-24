#!/usr/bin/env python3
"""Prepare, publish and verify a direct Bottery release from a Mac."""

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "kaskajp/bottery"
BUNDLE = "nu.4z.bottery"
FEED = "https://bottery.4z.nu/appcast.xml"
SPARKLE = Path(".build/Sparkle/bin")
EXPORT = Path.home() / "Library/Application Support/Bottery/Release/ExportOptions.plist"
NS = {"s": "http://www.andymatuschak.org/xml-namespaces/sparkle"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def run(*args, data=None, private=False):
    result = subprocess.run(args, input=data, capture_output=True)
    if result.returncode:
        # Signing diagnostics may contain account names, team IDs and local paths.
        if not private:
            sys.stderr.buffer.write(result.stderr[-2000:] or result.stdout[-2000:])
        raise ValueError(f"{Path(args[0]).name} failed during {args[1]}")
    return result.stdout


def git(*args):
    return run("git", *args).decode().strip()


def version_key(version):
    number = r"(0|[1-9][0-9]*)"
    match = re.fullmatch(rf"{number}\.{number}\.{number}(?:-beta\.([1-9][0-9]*))?", version)
    require(match, "Use a version like 1.0.1 or 0.1.0-beta.6.")
    major, minor, patch, beta = match.groups()
    return int(major), int(minor), int(patch), beta is None, int(beta or 0)


@dataclass(frozen=True)
class Release:
    version: str
    build: int

    @property
    def title(self):
        return "Bottery " + self.version.replace("-beta.", " Beta ")

    @property
    def notes(self):
        return Path("releases") / f"{self.version}.md"

    @property
    def prefix(self):
        return f"https://github.com/{REPO}/releases/download/v{self.version}/"

    @property
    def page(self):
        return f"https://github.com/{REPO}/releases/tag/v{self.version}"

    @property
    def filename(self):
        return f"Bottery-{self.version}-universal.zip"

    def project(self):
        text = Path("project.yml").read_text()
        settings = {"MARKETING_VERSION": self.version.split("-")[0], "CURRENT_PROJECT_VERSION": self.build}
        for name, value in settings.items():
            text, count = re.subn(rf"^( +{name}: )\S+$", rf"\g<1>{value}", text, flags=re.M)
            require(count == 1, f"Expected exactly one {name} in project.yml.")
        return text


def render_notes(release):
    path = release.notes
    require(path.is_file() and not path.is_symlink() and not path.parent.is_symlink(),
            f"Write the release notes in {path} first.")
    markdown = path.read_text().strip()
    require(markdown and len(markdown) <= 12000, "Supply concise Markdown release notes.")
    sensitive = (r"-----BEGIN |/Users/|file://|https?://[^/\s]+@|(?:gh[pousr]_|github_pat_)\w+|"
                 r"\b[\w-]{40,}\b|\.(?:p8|p12|pem)\b|(?:password|token|secret|api[_-]?key)\s*[:=]")
    require(not re.search(sensitive, markdown, re.I), "Review release notes for private data.")
    html = run("pandoc", "--sandbox", "--from=commonmark-raw_html", "--to=html5", "--wrap=none",
               data=markdown.encode()).decode()
    require(not re.search(r'<img\b|href="(?!https://)|\]\]>', html, re.I),
            "Use text and absolute HTTPS links only.")
    return f"<h3>{release.title}</h3>\n{html}"


def next_release(version, previous):
    item = ET.fromstring(previous).find("channel/item")
    require(item is not None and item.find("enclosure") is not None, "Missing current release.")
    url = item.find("enclosure").get("url", "")
    match = re.fullmatch(rf"https://github\.com/{REPO}/releases/download/v([^/]+)/Bottery-\1-universal\.zip", url)
    require(match, "Unexpected current download URL.")
    prior = match.group(1)
    require(version_key(version) > version_key(prior), f"Choose a newer version than {prior}.")
    return Release(version, 1 + int(item.findtext("s:version", "", NS)))


def download(url):
    return run("curl", "--proto", "=https", "--proto-redir", "=https", "-fsSL",
               "--retry", "2", "--max-time", "90", url)


def verify_feed(release, directory, html):
    feed = directory / "appcast.xml"
    archive = directory / release.filename
    run(SPARKLE / "sign_update", "--account", BUNDLE, "--verify", feed, private=True)
    channel = ET.parse(feed).find("channel")
    require(channel.findtext("s:bundleIdentifier", namespaces=NS) == BUNDLE, "Wrong app in feed.")
    item, = channel.findall("item")
    enclosure = item.find("enclosure")
    require(item.findtext("s:version", namespaces=NS) == str(release.build)
            and item.findtext("s:shortVersionString", namespaces=NS) == release.version.split("-")[0]
            and item.findtext("s:fullReleaseNotesLink", namespaces=NS) == release.page
            and item.findtext("description", "").strip() == html.strip()
            and enclosure.get("url") == release.prefix + archive.name
            and int(enclosure.get("length")) == archive.stat().st_size, "Release metadata mismatch.")
    signature = enclosure.attrib["{" + NS["s"] + "}edSignature"]
    run(SPARKLE / "sign_update", "--account", BUNDLE, "--verify", archive, signature, private=True)
    return feed.read_bytes()


def checksum(archive):
    return f"{hashlib.sha256(archive.read_bytes()).hexdigest()}  {archive.name}\n".encode()


def generate_feed(release, directory, html):
    archive = directory / release.filename
    archive.with_suffix(".html").write_text(html)
    run(SPARKLE / "generate_appcast", "--account", BUNDLE,
        "--download-url-prefix", release.prefix, "--full-release-notes-url", release.page,
        "--embed-release-notes", directory, private=True)
    archive.with_suffix(".zip.sha256").write_bytes(checksum(archive))
    return verify_feed(release, directory, html)


def check_app(release, app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == BUNDLE and info["CFBundleVersion"] == str(release.build)
            and info["CFBundleShortVersionString"] == release.version.split("-")[0]
            and info["SUFeedURL"] == FEED and info["SURequireSignedFeed"]
            and info["SUVerifyUpdateBeforeExtraction"] and info["SURequireFeedBundleIdentifier"],
            "Unexpected bundle, version or updater configuration.")
    public = run(SPARKLE / "generate_keys", "--account", BUNDLE, "-p", private=True).decode().strip()
    require(info["SUPublicEDKey"] == public, "Sparkle public key mismatch.")
    run("codesign", "--verify", "--deep", "--strict", app, private=True)
    for arch in ("arm64", "x86_64"):
        run("lipo", app / "Contents/MacOS/Bottery", "-verify_arch", arch)


def build_release(release, directory, html):
    require(EXPORT.is_file() and not EXPORT.stat().st_mode & 0o077,
            "Set up a private Developer ID export plist as documented in Distribution/README.md.")
    options = plistlib.loads(EXPORT.read_bytes())
    require(options.get("method") == "developer-id" and options.get("teamID"), "Check export settings.")
    print("Checking notarization access and building the universal app…", flush=True)
    auth = ["--keychain-profile", BUNDLE, "--output-format", "json"]
    run("xcrun", "notarytool", "history", *auth, private=True)
    run("swift", "test")
    run("bash", "scripts/archive-direct.sh")
    with tempfile.TemporaryDirectory() as work:
        export = Path(work) / "export"
        app = export / "Bottery.app"
        submission = Path(work) / "submission.zip"
        print("Exporting with Developer ID…", flush=True)
        run("xcodebuild", "-exportArchive", "-archivePath", "dist/Bottery-direct.xcarchive",
            "-exportPath", export, "-exportOptionsPlist", EXPORT, "-allowProvisioningUpdates", private=True)
        check_app(release, app)
        run("ditto", "-c", "-k", "--keepParent", app, submission)
        print("Waiting for Apple notarization…", flush=True)
        result = json.loads(run("xcrun", "notarytool", "submit", submission, *auth, "--wait", private=True))
        require(result.get("status") == "Accepted", "Notarization was not accepted. Check notarytool history.")
        run("xcrun", "stapler", "staple", app, private=True)
        run("xcrun", "stapler", "validate", app, private=True)
        run("spctl", "--assess", "--type", "execute", app, private=True)
        directory.mkdir(parents=True, exist_ok=False)
        run("ditto", "-c", "-k", "--keepParent", app, directory / release.filename)
    return generate_feed(release, directory, html)


def feed_commit(parent, feed, version):
    # Build a one-file tree without ever switching branches or using the working index.
    blob = run("git", "hash-object", "-w", "--stdin", data=feed).decode().strip()
    tree = run("git", "mktree", data=f"100644 blob {blob}\tappcast.xml\n".encode()).decode().strip()
    return git("commit-tree", tree, "-p", parent, "-m", f"Publish Bottery {version} update feed")


def verify_download(release, directory):
    archive = directory / release.filename
    for filename, expected in [(archive.name, archive.read_bytes()), (archive.name + ".sha256", checksum(archive))]:
        require(download(release.prefix + filename) == expected, f"Published {filename} differs from local copy.")


def publish(release, directory, html, parent, resume):
    require(git("branch", "--show-current") == "main" and not git("status", "--porcelain"),
            "Commit the reviewed version, notes and app changes first. Publish from a clean main.")
    commit = git("rev-parse", "HEAD")
    require(commit == git("rev-parse", "origin/main"), "Push main and check that it is up to date.")
    require(Path("project.yml").read_text() == release.project(), "Prepare the version and build number first.")
    git("ls-files", "--error-unmatch", release.notes)
    require(git("ls-tree", "--name-only", parent) == "appcast.xml", "Unexpected files on updates branch.")
    previous = run("git", "show", f"{parent}:appcast.xml")
    require(download(FEED) == previous, "Live feed differs from the updates branch.")
    tag = "v" + release.version
    if resume:
        feed = verify_feed(release, directory, html)
    else:
        require(not git("ls-remote", "origin", f"refs/tags/{tag}"), "Tag already exists.")
        require(not directory.exists(), "Use a fresh output directory or resume a published release.")
        run("gh", "auth", "status", "--active", "--hostname", "github.com", private=True)
        feed = build_release(release, directory, html)
        archive = directory / release.filename
        require(not git("status", "--porcelain") and git("rev-parse", "HEAD") == commit,
                "Checkout changed during the build.")
        print("Publishing the verified ZIP and checksum on GitHub…", flush=True)
        run("gh", "release", "create", tag, archive, archive.with_suffix(".zip.sha256"),
            "--repo", REPO, "--target", commit, "--title", release.title, "--notes-file", release.notes,
            *(["--prerelease"] if "-beta." in tag else []))
    remote = git("ls-remote", "origin", f"refs/tags/{tag}")
    require(remote.split() == [commit, f"refs/tags/{tag}"], "Missing tag or unexpected release commit.")
    verify_download(release, directory)
    new = feed_commit(parent, feed, release.version)
    git("push", "origin", f"{new}:refs/heads/updates")
    print("Waiting for the signed feed to reach the public URL…", flush=True)
    for attempt in range(34):
        live = download(FEED)
        if live == feed:
            print(f"Live and verified: {release.page}")
            return
        require(live == previous, "Unexpected feed published. Check the updates branch.")
        time.sleep(10)
    raise ValueError("Feed pushed, but the public URL still serves the old version. Verify before announcing.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--prepare", action="store_true", help="Update project.yml for review")
    mode.add_argument("--publish", action="store_true", help="Sign, notarize and publish the reviewed commit")
    mode.add_argument("--resume", action="store_true", help="Promote an already uploaded, verified release")
    args = parser.parse_args()
    version_key(args.version)
    os.chdir(ROOT)
    os.umask(0o077)
    if args.prepare or args.publish or args.resume:
        for option in ([], ["--push"]):
            url = git("remote", "get-url", *option, "origin")
            require(url.removesuffix(".git") in (f"git@github.com:{REPO}", f"https://github.com/{REPO}"),
                    "Unexpected release repository.")
        git("fetch", "--no-tags", "origin", "main", "updates")
    parent = git("rev-parse", "origin/updates")
    release = next_release(args.version, run("git", "show", f"{parent}:appcast.xml"))
    html = render_notes(release)
    print(f"{release.title} (build {release.build})\n\n{release.notes.read_text().strip()}\n", flush=True)
    directory = Path("dist/releases") / args.version
    if args.publish or args.resume:
        publish(release, directory, html, parent, args.resume)
        return
    if args.prepare:
        Path("project.yml").write_text(release.project())
    preview = Path("dist/previews") / f"{args.version}.html"
    preview.parent.mkdir(parents=True, exist_ok=True)
    preview.write_text(html)
    print(f"Sparkle preview: {preview}. Nothing published.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, ET.ParseError, KeyError) as error:
        sys.exit(f"Release stopped. {error}")
