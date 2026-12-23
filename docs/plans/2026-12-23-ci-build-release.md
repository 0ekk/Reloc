# CI build and release pipeline

## Context

Reloc needs an iOS build that embeds the MFi credentials and produces an unsigned IPA for
sideloading (LiveContainer / AltStore re-sign on install). The repository owner is on a free
GitHub account.

## Problem

GitHub-hosted macOS runners are never allocated to this free account: jobs stay queued and are
cancelled after ~15 min with "The job was not acquired by Runner of type hosted" and a macOS
arm64 capacity-constraint notice. Linux runners work; macOS does not. So GitHub Actions cannot
build this app here.

## Decisions

- Build on Codemagic (separate macOS pool, free tier) instead of GitHub Actions.
- `codemagic.yaml`, workflow `reloc-ipa`:
  - `instance_type: mac_mini_m2`, `xcode: latest` (iOS 26+ SDK, required for Liquid Glass).
  - MFi credentials come from a Codemagic secure variable group `mfi`
    (`MFI_CERTIFICATE_P7B_B64`, `MFI_IDENTITY_PK8_B64`, base64).
  - Build unsigned (`CODE_SIGNING_ALLOWED=NO`), package the `.app` into `Payload/` as
    `Reloc-<version>.ipa`.
  - `triggering: events: [tag]` — a tag push builds; manual builds stay available.
  - On a tag build (`CM_TAG` set), publish the IPA to a GitHub Release with `gh release create`
    using a personal access token from the Codemagic secure group `github` (`GH_TOKEN`, `repo` scope).
- Remove `.github/workflows/build.yml`: it can never run on this account.

## Impact

- Releases: push `vX.Y.Z` -> Codemagic builds and creates the GitHub Release with the IPA.
- The GitHub repo secrets `MFI_*` are now unused (build.yml is gone) but left in place, harmless.
- Tech debt: the IPA ships the MFi certificate and key as plaintext files in the bundle (original
  Reloc design). Encrypting them (as iReloc does) is out of scope here; recorded for later.

## Implementation record

- 2026-12-23: added Codemagic workflow; set `xcode: latest`; added tag trigger + GitHub Release
  publishing; removed `build.yml`.
- Verification: the manual `xcode: latest` build was device-verified on iOS 27.3.1. The tag-triggered
  auto-publish path is pending its first `v*` tag push.
