#!/usr/bin/env python3
"""Discover GitHub repositories and create private Gitea pull mirrors."""

import json
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

GITHUB = "https://api.github.com"
GITEA = "http://gitea.gitea.svc.cluster.local:3000/api/v1"
OWNER = "miklyx"


def request(url, token, body=None, allow_not_found=False, method=None):
    headers = {
        "Accept": "application/json",
        "Authorization": f"token {token}",
        "User-Agent": "gitea-github-mirror",
    }
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    try:
        with urlopen(Request(url, data=data, headers=headers, method=method), timeout=600) as response:
            return json.load(response)
    except HTTPError as error:
        if allow_not_found and error.code == 404:
            return None
        raise RuntimeError(f"HTTP {error.code} from {url.split('/')[2]}") from error
    except (URLError, TimeoutError) as error:
        raise RuntimeError(f"Cannot reach {url.split('/')[2]}: {error.reason if isinstance(error, URLError) else 'timeout'}") from error


def github_repositories(token):
    user = request(f"{GITHUB}/user", token)
    if user.get("login", "").lower() != OWNER:
        raise RuntimeError("GitHub token does not belong to the expected account")
    page = 1
    while True:
        repositories = request(
            f"{GITHUB}/user/repos?per_page=100&affiliation=owner&page={page}", token
        )
        if not isinstance(repositories, list):
            raise RuntimeError("Unexpected GitHub repository list")
        for repository in repositories:
            if repository["owner"]["login"].lower() == OWNER:
                yield repository
        if len(repositories) < 100:
            return
        page += 1


def sync(github_token, gitea_token):
    repositories = list(github_repositories(github_token))
    failures = 0
    for repository in repositories:
        name = repository["name"]
        path = quote(name, safe="")
        try:
            existing = request(
                f"{GITEA}/repos/{OWNER}/{path}", gitea_token, allow_not_found=True
            )
            source = f"https://github.com/{OWNER}/{path}.git"
            if existing is not None:
                if not existing.get("mirror") or not existing.get("private"):
                    raise RuntimeError("Existing repository is not a private pull mirror")
                if existing.get("original_url") != source:
                    raise RuntimeError("Existing mirror points to a different source")
            else:
                request(
                    f"{GITEA}/repos/migrate",
                    gitea_token,
                    {
                        "clone_addr": source,
                        "auth_username": OWNER,
                        "auth_password": github_token,
                        "repo_owner": OWNER,
                        "repo_name": name,
                        "private": True,
                        "mirror": True,
                        "mirror_interval": "24h",
                        "service": "git",
                        "lfs": True,
                    },
                )
                print(f"Created private mirror: {name}", flush=True)
            request(
                f"{GITEA}/repos/{OWNER}/{path}",
                gitea_token,
                {
                    "mirror_username": OWNER,
                    "mirror_password": github_token,
                    "enable_prune": False,
                },
                method="PATCH",
            )
        except (RuntimeError, ValueError, KeyError) as error:
            failures += 1
            print(f"Failed to mirror {name}: {error}", file=sys.stderr, flush=True)
    print(f"Found {len(repositories)} GitHub repositories; failures: {failures}", flush=True)
    if failures:
        raise RuntimeError("Some repositories could not be mirrored")


def main():
    try:
        with open("/secrets/github/token", encoding="utf-8") as file:
            github_token = file.read().strip()
        with open("/secrets/gitea/token", encoding="utf-8") as file:
            gitea_token = file.read().strip()
        if not github_token or not gitea_token:
            raise RuntimeError("A synchronization token is empty")
        sync(github_token, gitea_token)
    except (RuntimeError, OSError, ValueError, KeyError) as error:
        print(f"Mirror discovery failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
