# Publishing

Addon and Companion releases are separate.

| Trigger | Workflow | Result |
| --- | --- | --- |
| Tag `vX.Y.Z` | `.github/workflows/release.yml` | CurseForge, Wago and a GitHub release |
| Tag `vX.Y.Z-rcN` (also `-beta`, `-alpha`) | `release.yml` | GitHub pre-release only, no store upload |
| Tag `companion-vX.Y.Z` | `.github/workflows/companion-release.yml` | GitHub release with the Companion archives, not marked "Latest" |
| Run workflow by hand | either | Dry run: artifacts only, nothing is published |

Any other `v*` tag fails before the gates.

## One-time setup

1. Create the project on CurseForge and Wago. Select MIT as the license.
2. Add the IDs to **both** `SellThat/SellThat_Vanilla.toc` and `SellThat/SellThat_Camelot.toc`, below `## Author:`. The lines must be the same in the two files:

   ```
   ## X-Curse-Project-ID: <CurseForge project ID>
   ## X-Wago-ID: <Wago project ID>
   ```

3. Add the repository secrets `CF_API_TOKEN` and `WAGO_API_TOKEN` (Settings > Secrets and variables > Actions). GitHub provides the token for the GitHub release.
4. Use the text and images in [listing.md](listing.md).

A store is skipped when its ID or its secret is missing. The workflow still succeeds, so read the packager log after each release.

## Release the addon

1. Archive the OpenSpec change. Set the same `## Version:` in both TOC files and add the matching `## X.Y.Z` section to `CHANGELOG.md`.
2. Merge, then run `sh tools/check-version.sh vX.Y.Z` on the merge commit.
3. Run `make verify-release` on that clean commit. A failure blocks the tag.
4. Optional: run **SellThat addon release** by hand on that commit and test the ZIP from the artifact.
5. Tag that commit `vX.Y.Z` and push the tag. The owner approves each publication.

The workflow runs these gates on the tagged commit: tag against both TOC files and the changelog, `make test`, `check`, `package-check`, `mutate`, `test-ct` (Era and Forever), `plan`, `test-size`, `test-size90` and `check-companion`. [BigWigs packager](https://github.com/BigWigsMods/packager) then builds one ZIP. `tools/check_package.py` compares every file in it with the checkout before the first upload. A failed step stops the release. The GitHub release holds that ZIP and its `.sha256` file.

## Release a candidate

A candidate has its own version. Set `## Version: X.Y.Z-rc1` in both TOC files, add `## X.Y.Z-rc1` to `CHANGELOG.md`, commit, then push the tag `vX.Y.Z-rc1`. For the stable release, set `X.Y.Z` in a new commit and tag that commit.

## Check the package locally

```
make package-check                                   # archive check, tag channels, workflow rules
make package PACKAGER=/path/to/packager/release.sh   # build and verify .release/*.zip, no upload
```

`make package` needs Bash 4.3 or newer (on macOS, set `BASH_BIN`), `jq` and `zip`. Check out the packager at the commit named in `release.yml`, outside the project. The packager needs a normal clone: it does not run in a linked Git worktree. It packages tracked files only, and the check compares them with your working tree.

The CheckThat commit is named in both `ci.yml` and `release.yml`. Change both together; `make package-check` fails when they differ.

## Release the Companion alone

Change `version` in `companion/Cargo.toml`, check that `companion/RELEASE_NOTES.md` is still true (it becomes the text of the GitHub release), run `make check-companion`, then push a `companion-vX.Y.Z` tag. It builds for macOS arm64 (`macos-15`), macOS x86_64 (`macos-15-intel`), Windows and Linux. An addon tag does not build the Companion. The macOS and Windows builds are not signed, so the operating system can show a warning.

## Check the release

- The ZIP has one `SellThat/` folder with both TOC files, `Libs/`, `Media/icon.tga`, `LICENSE`, `THIRD_PARTY.md` and `CHANGELOG.md`.
- The tag, both TOC files, the changelog and the file name have the same version.
- Install the ZIP on both clients: once as a clean install and once over the previous version.
- Record the commit and the ZIP's SHA-256 in the release issue.

## Roll back

Keep the previous ZIP. Mark the bad release as a pre-release on GitHub and archive its file on each store. Publish a new patch version. Do not move or reuse a tag.
