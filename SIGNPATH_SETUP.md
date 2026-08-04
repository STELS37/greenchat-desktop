# SignPath Foundation onboarding

This repository is technically prepared for SignPath Foundation open-source code signing. The release workflow remains disabled until SignPath approves the project and creates the organization, project, certificate and signing-policy records.

## Repository identity

- GitHub repository: `STELS37/greenchat-desktop`
- license: AGPL-3.0-or-later
- Windows build system: GitHub Actions on `windows-latest`
- signing workflow: `.github/workflows/windows-artifacts.yml`
- artifact configuration proposal: `.signpath/artifact-configurations/windows-release.xml`
- code signing policy: `CODE_SIGNING_POLICY.md`
- privacy policy: `PRIVACY.md`
- security reporting: `SECURITY.md`

## Foundation application checklist

1. Keep this repository public.
2. Enable multi-factor authentication for every maintainer, reviewer and SignPath approver.
3. Enable GitHub private vulnerability reporting.
4. Install the SignPath GitHub App for this repository when SignPath supplies the organization.
5. Submit the SignPath Foundation open-source application using this repository and its existing `v1.0.0-beta.6-unsigned` release as the released-product baseline.
6. Import and review `.signpath/artifact-configurations/windows-release.xml` against a real unsigned artifact sample.
7. Ensure signing requests require manual approval.
8. Separate author, reviewer and approver duties before the first signed production release.

## GitHub configuration after approval

Create one Actions secret:

```text
SIGNPATH_API_TOKEN
```

Create these Actions variables using the values assigned by SignPath:

```text
SIGNPATH_ENABLED=1
SIGNPATH_ORGANIZATION_ID=<organization id>
SIGNPATH_PROJECT_SLUG=<project slug>
SIGNPATH_SIGNING_POLICY_SLUG=<manual release signing policy slug>
SIGNPATH_ARTIFACT_CONFIGURATION_SLUG=<Windows release artifact configuration slug>
```

`SIGNPATH_ENABLED` must stay absent or `0` until every other value is configured and the artifact configuration has been validated by SignPath.

## First signed trial

Dispatch the `windows-artifacts` workflow from public `master` with:

```text
mode=signpath
source_sha=<current master SHA or empty>
server_origin=https://greenchat.globalsystem.cc
publish_release=false
```

The workflow:

1. checks the exact public source SHA and public-source boundary;
2. runs TypeScript and Windows release-contract tests;
3. builds unsigned `GreenChat.exe`, NSIS and MSI artifacts;
4. uploads those exact files to GitHub Actions;
5. submits the GitHub artifact ID to SignPath;
6. waits for manual SignPath approval;
7. downloads the signed result;
8. verifies the signer and trusted timestamp;
9. creates a signed portable ZIP and release manifest;
10. uploads a private-to-the-workflow signed candidate for review.

Only after that trial succeeds should `publish_release=true` be used.

## Installer recommendation

The MSI is the preferred signed installer because the SignPath artifact configuration deep-signs the `GreenChat.exe` payload and then signs the MSI container. The NSIS setup receives an outer Authenticode signature, but NSIS is not a SignPath deep-signable composite format; users who require payload-level verification should use the MSI or signed portable package.
