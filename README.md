<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="media/dark_logo.png">
    <source media="(prefers-color-scheme: light)" srcset="media/light_logo.png">
    <img src="media/light_logo.png" width="74%" alt="Whonix-Cloud">
  </picture>
</p>


  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0%2B-2f3542?style=for-the-badge&logo=unlicense&logoColor=white" alt="License AGPL-3.0+"></a>
  <a href="https://github.com/tabletseeker/whonix-cloud/issues"><img src="https://img.shields.io/github/issues/tabletseeker/whonix-cloud?style=for-the-badge&color=26b861&logo=helpdesk&logoColor=white" alt="GitHub issues"></a>
  <a href="https://github.com/tabletseeker/whonix-cloud/discussions"><img src="https://img.shields.io/github/discussions/tabletseeker/whonix-cloud?style=for-the-badge&logo=github" alt="GitHub Discussions"></a>
  <a href="https://github.com/tabletseeker/whonix-cloud/releases"><img src="https://img.shields.io/github/v/release/tabletseeker/whonix-cloud?include_prereleases&style=for-the-badge&logo=github" alt="Latest release"></a>
  <a href="https://github.com/tabletseeker/whonix-cloud/actions/workflows/matrix-release.yaml"><img src="https://img.shields.io/github/actions/workflow/status/tabletseeker/whonix-cloud/matrix-release.yaml?branch=master&style=for-the-badge&logo=bilibili&logoColor=white&label=pipeline" alt="CI status"></a>

<p align="center">
  <strong>Near-Zero Trust, Deterministic, End-to-End Verifiable, CI Build Infrastructure for Kicksecure™ &amp; Whonix™</strong><br>
  <em> Public Github CI Builds • Vanilla Upstream derivative-maker • Nested KVM Isolation • Rootless Buildah / Podman Containerization • Sequoia-PGP </em>
</p>


<p align="center">
  <a href="#-start-here">Start here</a> ·
  <a href="#%EF%B8%8F-ci-architecture">Architecture</a> ·
  <a href="#%EF%B8%8F-build-modes--schedules">Build modes</a> ·
  <a href="#-verify-a-release">Verify releases</a> ·
  <a href="#%EF%B8%8F-local-building--operations">Build locally</a>
</p>

---

Maintained by Whonix contributors, Whonix-Cloud™ aims to provide maximum transparency and reproducibility of the entire Kicksecure and Whonix build process by delivering upstream equivalent, cryptographically signed production releases, using the official derivative-maker build scripts, while executing and publishing the complete pipeline via GitHub Actions CI, featuring detailed trace logs of every single command, live tracking of every individual stage and 24h rotating nightly releases. To ensure maximum security and consistency, all CI build runners are encapsulated inside an accelerated QEMU guest, based on a pinned Debian Trixie Cloud image, which itself is assembled and verified during the build. Every tag and release asset is publicly created, tracked, signed, verified and uploaded directly via Github CI & Releases, without the use or involvement of any external servers, tools or third parties.

<p align="center">
<img src="https://github.com/tabletseeker/whonix-cloud/blob/master/media/runner.png" width=100% height=100%>
</p>

---

## 🧭 Roadmap & Navigation

| Section | Focus Area | Key Artifacts & Scripts |
| :--- | :--- | :--- |
| [**1. Start Here**](#-start-here) | Purpose, scope, downloads, and first steps | `README.md`, `.github/` |
| [**2. Highlights & Core Design**](#-highlights) | Transparency, isolation, provenance, and caching | `matrix.yaml`, `container.yaml`, `oci/*` |
| [**3. Changes & Goals**](#-modifications) | Unmodified core, Isolated CI, Repository Vision | `oci/*`, `.github/*`, `help-steps/ci-signing-setup` |
| [**4. Images & Releases**](#-images--releases) | Production releases, nightlies, assets, and verification | `gather-artifacts.sh`, `render-notes.py` |
| [**5. CI Architecture**](#%EF%B8%8F-ci-architecture) | Control plane, runner, guest, and OCI container | `resolve-config.sh`, `vm-setup.sh`, `derivative-maker-oci-run` |
| [**6. Debian Guest Base Image**](#debian-guest-image-pipeline) | Base Image that hosts build container | `build-debian-base.sh`, `verify-debian-base.sh` |
| [**7. Build Modes & Schedules**](#%EF%B8%8F-build-modes--schedules) | Release, nightly, cache, and concurrency behavior | `resolve-config.sh`, `generate-matrix.sh`, `publish-release.sh` |
| [**8. Matrix Asset System**](#-matrix-asset-system) | JSON descriptors, presets, bundles, and validation | `.github/scripts/matrix-assets/`, `generate-matrix.sh` |
| [**9. Caching**](#-multi-layer-caching) | Debian base, OCI image, and approximate package caches | `prepare-debian-base`, `update-approx-cache`, `vm-sync-helper.sh` |
| [**10. Security & Signing**](#%EF%B8%8F-security--signing) | Secrets, provenance, signatures, and trust boundaries | `ci-signing-setup`, `git_sanity_test`, `publish-release.sh` |
| [**11. Local Building & Operations**](#%EF%B8%8F-local-building--operations) | Local OCI builds and maintenance runbook | `derivative-maker-oci-run`, `build-debian-vm-base.sh` |
| [**12. Troubleshooting & Contributing**](#-troubleshooting--contributing) | Diagnostics, failures, review checklist, and changes | `CONTRIBUTING.md`, workflow logs |
| [**13. Credits & Community**](#-credits--community) | Upstream projects, maintainers, support, and discussions | `derivative-maker`, Kicksecure, Whonix |

---

## 🚀 Start here

> [!IMPORTANT]
> **Scope and assurance.** Whonix-Cloud™ renders the pipeline footprint,
> build inputs, orchestration, workflow logs and release process highly auditable and transparent.
> While public logs and build tracing vastly improve reproducibility, they do not eliminate trust in the GitHub infrastructure or Debian package mirrors.
> **Always** review the exact source revision and verify signatures with the prescribed keys obtained through trusted channels.

### Purpose & Architecture

**Whonix-Cloud™** has two core objectives:
1. **Upstream Contingency:** Provide an independent, verifiable build pipeline in case upstream infrastructure is ever compromised or unavailable.
2. **Public, Auditable Production:** Make the end-to-end creation of Kicksecure and Whonix images completely transparent, reproducible, and publicly observable via GitHub Actions.

To achieve this, build coordination and automation adheres to the following principals:

- **Resolving** workflow events and matrix dispatch.
- **Provisioning** an isolated Debian Trixie guest VM under QEMU/KVM.
- **Executing** `derivative-maker` inside a Podman OCI compliant container.
- **Restoring** `approx` APT, base image and OCI caches.
- **Staging** complete build logs, manifests, and SHA-512 checksums.
- **Signing** all (isolated) artifacts with **Sequoia OpenPGP** and **Signify** (upstream convention).
- **Publishing**  Official Production or rolling Nightly Releases.

| Goal | Start with |
| :--- | :--- |
| Download an image | [Whonix-Cloud Releases](https://github.com/tabletseeker/whonix-cloud/releases) |
| Verify an artifact | [Verify a release](#-verify-a-release) |
| Understand CI | [CI architecture](#%EF%B8%8F-ci-architecture) |
| Build locally | [Local building](#%EF%B8%8F-local-building--operations) |
| Add a matrix target | [Matrix asset system](#-matrix-asset-system) |
| Investigate a failure | [Troubleshooting](#-troubleshooting--contributing) |
| Ask a question | [GitHub Discussions](https://github.com/tabletseeker/whonix-cloud/discussions) |
| Report a defect | [GitHub Issues](https://github.com/tabletseeker/whonix-cloud/issues) |

### Project boundaries

Whonix-Cloud **does**:

- Publicly create, sign, verify and dispatch builds.
- Generate and validate descriptor-driven matrices.
- Resolve source revisions, versions, tags, and publication targets.
- Isolate builds behind runner, guest VM, and OCI container boundaries.
- Produce detailed logs, manifests, checksums, and signatures.
- Preserve a public, inspectable workflow trace of the entire pipeline.

Whonix-Cloud **does not**:

- Remove trust in GitHub, upstream Debian repositories or mirrors.
- Modify official Whonix or Kicksecure source code.
- Replace official Whonix or Kicksecure installation guidance.

### Upstream relationship and future goals

The design intent is to make publicly accessible **all** aspects of Whonix/Kicksecure production, while fully maintaining official Kicksecure/Whonix source code integrity and immutability.

> [!NOTE]
> This repository tracks upstream `derivative-maker` source code and exclusively makes changes to Github CI
> orchestration, while leaving Whonix/Kicksecure packages or any other official infrastructure completely pristine and unmodified.

See [🔽 Changes & Goals](#-modifications) for further details.

---

## ✨ Highlights

- **100% Build Transparency:** Public workflow logs, build manifests, source revisions, checksums, and signatures make build provenance inspectable.
- **Nested KVM Isolation:** QEMU/KVM confines privileged device, mount, chroot, and image-conversion operations to an idempotent Debian Trixie guest that is created and verified internally.
- **No 3rd Party Resources:** All build assets, i.e. scripts, workflows, keys etc. are directly accessible and traceable.
- **Unmodified Upstream Core:** Changes are exclusively made to the CI implementation. Official Whonix/Kicksecure related code remains completely unmodified.
- **End-to-End Supply Chain Security:** Enforces upstream identical Sequoia commit and tag signature policies.
- **Three Dedicated CI Modes (`release`, `nightly`, `cache`):**
  * **Production Releases:** Auto-incremented with new point releases, featuring full OpenPGP/Signify signatures and SHA-256/SHA-512 manifests.
  * **Daily Nightlies (`06:00 UTC`):** Rolling 24h `nightly` builds with in-place asset replacement and automatic tag rollback on failure.
  * **Weekly Cache Warmups (`Monday 00:05 UTC`):** Pre-warms weekly `approx` APT caches, Debian Trixie Base QUEMU image and Podman/Buildah OCI container image across all Whonix/Kicksecure flavors.
- **Descriptor-Driven Matrix:** JSON presets select flavors, architectures,targets, container engines, and package options.
- **Three Cache Layers:** Debian base image, OCI image archive, and cumulative`approx` package repository.
- **End-to-End Supply Chain Security:** Enforces upstream identical Sequoia commit and tag signature policies.  checksums, detached signatures, and upstream sanity tooling.
- **Automated Asset Handling:** Worker artifacts are gathered, deduplicated,split for upload limits, and merged into release notes.
-  **Full system integration:** All available configuration options of `derivative-maker` are leveraged to create production (`dm-build-official`) or custom releases.
- **Containerization with Podman:**  Featuring the fully open-source, engine-agnostic `derivative-maker-oci`. An upgrade to my originally contributed `derivative-maker-docker` solution still used upstream.
- **Dynamic JSON Matrix Expansion:** Modular asset definitions expand individual flavors or bundle presets into parallel matrix workers.
- **Clean Artifacts Display:** A neatly organized, collapsed artifact view is automatically generated with every release.
- **Code Sophistication:** The full pipeline is written solidly using best practices and prescribed SoD/SoC workflow logic.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🔄 Modifications

### Commit Overview

Removed files:
```
- .github/*
```
Reason: Upstream CI only runs isolated validation checks and dry run steps that a full build pipeline inherently performs while producing actual release artifacts.

Scope: Minimal

Priority: Low

Added files:
```
  - oci/*
  - help-steps/ci-signing-setup
  - .github/*
  - .github/actions/*
  - .github/scripts/*
  - .github/workflows/*
  - media/*
  - README.md
```
Reason:
* Upgrade deprecated and semi-closed source (docker) `derivative-maker-docker`
  * This docker implementation for derivative-maker was originally designed ([whonix-builder](https://github.com/tabletseeker/whonix_builder)) and later refined/contributed upstream by @tabletseeker.
  * The new `derivative-maker-oci` improves systemd initialization, modernizes/simplifies the codebase using buildah and enables the use of multiple (open) engines, i.e. podman, nerdctl, buildah, colima etc.
  * See [🔽 Derivative-Maker-OCI](https://github.com/tabletseeker/whonix-cloud/blob/master/oci/README.md) to view the full oci documentation.
* Establish signing setup and buildconfig.d optimization
* Implement Whonix-Cloud™ CI Workflows and Scripts

Scope: Medium

Priority: High

@tabletseeker upstream commits:
https://github.com/adrelanos/derivative-maker/commits?author=tabletseeker&before=077c50645bebdb4d871abdb91a55a6f2f8a63701+35

Whonix-Cloud™ commits:
https://github.com/tabletseeker/whonix-cloud/commits/master/

### Goals

The ultimate goal of this project is to transform Whonix Development and Release Cycles into a publicly interactive experience, allowing community members to jointly decide the direction of development, while enabling the general public to build, inspect, customize, and cryptographically sign their own images through automated CI workflows.

At the time of writing this repo strictly acts as an upstream tracker/wrapper that publicly builds, verifies and releases vanilla Whonix/Kicksecure tags.
Thus, no changes have been and will be made to any core infrastructure, packages or other files of any official nature, until there has been an official announcement.

## 📦 Images & Releases

### Release channels

Ready-to-use VM images are published through
[Whonix-Cloud Releases](https://github.com/tabletseeker/whonix-cloud/releases).

| Release channel | Tag pattern | Freshness | Publication behavior |
| :--- | :--- | :--- | :--- |
| Production release | `<prefix>.<N>-release` | Frozen by default | Immutable versioned tag and Release |
| Nightly | `nightly` | Current in scheduled preset | Rolling prerelease with asset replacement |
| Cache | None | Frozen or current | No public Release or public cache artifacts |


> [!Tip]
> Nightly builds stage all assets into a draft release under a temporary staging tag, before atomically promoting the draft to a nightly release.
> This ensures the release timestamp reflects the exact moment each new nightly goes live while preventing 404 errors or partial asset states during uploads.

### Release artifact layout

A release combines:

- Primary image archives.
- Split image chunks when upload limits require them.
- SHA-512 checksum manifests.
- OpenPGP `.asc` detached signatures.
- Signify `.sig` signatures when present.
- Build and worker logs.
- Per-worker build manifests.
- Release notes and digest blocks.

> [!NOTE]
> Each Release Type displays the following layout, i.e. manifest + assets, in a collapsed view.

<img src="media/manifest_nightly_cli.png" height="25%" width="25%" alt="Example nightly manifest table"> <img src="media/manifest_release_cli.png" height="25%" width="25%" alt="Example release manifest table">

<img src="media/manifest_release_lxqt.png" height="25%" width="25%" alt="Example release manifest table"> <img src="media/manifest_nightly_lxqt.png" height="25%" width="25%" alt="Example release manifest table">

<img src="media/asset_display.png" height="80%" width="80%" alt="Example categorized release assets">

[🔼 Back to Top](#-roadmap--navigation)

---

## 🔍 Verify a release

> [!CAUTION]
> Do not boot or import an image that fails checksum or signature verification.

### 1. Select the Release

Open [Whonix-Cloud Releases](https://github.com/tabletseeker/whonix-cloud/releases)
and verify:

- Release channel.
- Architecture.
- Flavor.
- Target format.
- Freshness.
- Source revision.
- Signature and checksum files.

### 2. Reassemble split images

```sh
cat Kicksecure-LXQt-<version>.Intel_AMD64.qcow2.libvirt.xz.part_* \
  > Kicksecure-LXQt-<version>.Intel_AMD64.qcow2.libvirt.xz
```

Use the exact filename shown by the selected Release.

### 3. Verify SHA-512 checksums

```sh
sha512sum --ignore-missing -c *.sha512sums
```

A successful checksum proves file identity against the digest manifest.
It does not authenticate the publisher.

### 4. Verify OpenPGP

```sh
sq verify \
  --signer-file whonix-developer-tabletseeker.asc \
  --signature-file Kicksecure-CLI-<version>.Intel_AMD64.qcow2.libvirt.xz.asc \
  Kicksecure-CLI-<version>.Intel_AMD64.qcow2.libvirt.xz
```

Obtain the signing certificate through a trusted channel. Adapt the filename
and certificate to the selected Release.

### 5. Verify Signify

Signify uses a separate Ed25519 key system independent of OpenPGP. Download **`whonix-cloud-signify.pub`** and the matching `.sig` file (published for metadata, `.sha512sums`, `.dm-buildinfo`, and `.torrent` files under 10 MB) from the GitHub Release, then verify:

```bash
signify-openbsd -V \
  -p whonix-cloud-signify.pub \
  -m <artifact-filename> \
  -x <artifact-filename>.sig
```
> [!NOTE]
> On OpenBSD, the command is `signify`; on Debian install `signify-openbsd`.

### 6. Extract only after verification

```sh
unxz -kv Kicksecure-LXQt-<version>.Intel_AMD64.qcow2.libvirt.xz
```

[🔼 Back to Top](#-roadmap--navigation)

---

## 🏗️ CI Architecture

### 4-Layer Execution Pipeline

Whonix-Cloud™ separates orchestration, runner-host virtualization, guest build
operations, and OCI execution across four layers:

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│ Layer 1: GitHub Actions Control Plane (.github/workflows/matrix.yaml)        │
│  ├── resolve-config       (Maps manual inputs / cron schedules -> env vars)  │
│  ├── select-matrix-assets (Validates JSON presets -> parallel build matrix)  │
│  ├── resolve-version      (Queries release tags -> semantic version & tag)   │
│  ├── dm-matrix            (Fans out parallel container.yaml worker jobs)     │
│  └── publish              (Deduplicates assets, signs tag, publishes release)│
└──────────────────────────────────────┬───────────────────────────────────────┘
                                       │ workflow_call (per matrix asset)
                                       ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│ Layer 2: Ubuntu Runner Host (.github/workflows/container.yaml)               │
│  ├── setup-host.sh         (Optional runner cleanup, KVM udev, QEMU install) │
│  ├── prepare-debian-base   (Restores or builds pinned 75G Debian QCOW2)      │
│  ├── actions/cache         (Restores weekly OCI image & approx repo archive) │
│  └── vm-setup.sh           (Creates CoW overlay, boots KVM guest, SSH bridge)│
└──────────────────────────────────────┬───────────────────────────────────────┘
                                       │ SSH (127.0.0.1:2222) + tar/zstd streams
                                       ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│ Layer 3: Ephemeral KVM Guest VM (Debian Trixie, 4 vCPU, 8 GiB RAM)           │
│  ├── vm-provision.sh       (Installs podman, buildah, sq, qemu-utils)        │
│  ├── vm-sync-helper.sh     (Restores /home/debian/approx_cache_mnt & OCI)    │
│  └── vm-build.sh           (Clones repo at GITHUB_SHA, launches OCI runner)  │
└──────────────────────────────────────┬───────────────────────────────────────┘
                                       │ Buildah / Podman OCI Container
                                       ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│ Layer 4: Derivative-Maker OCI Container (oci/derivative-maker-oci-run)       │
│  ├── ci-signing-setup      (Imports GPG/sq keys, signify key, sq-git check)  │
│  └── dm-build-official     (cowbuilder, grml-debootstrap, approx :9977)      │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Layer 1 — GitHub Actions control plane

- Resolves event-specific configuration.
- Validates matrix JSON.
- Resolves version and tag.
- Starts reusable worker jobs.
- Runs publication for non-cache modes.

### Layer 2 — Ubuntu runner host

- Runs host preparation.
- Builds or restores the Debian cloud image.
- Restores OCI and `approx` archives.
- Creates a copy-on-write working overlay.
- Boots the KVM guest.

### Layer 3 — Debian Trixie guest

- Installs guest tooling.
- Restores cache data.
- Checks out the selected source revision.
- Executes the OCI build workflow.

### Layer 4 — OCI build environment

- Builds the container using Buildah.
- Loads or imports it into the selected engine.
- Runs derivative-maker.
- Provides signing setup and build configuration.

> [!Note]
> The runtime OCI container is privileged for low-level build operations and
> maps host device access from `/dev`. Fully Rootless operation of the build container via Buildah is still in development.

## Execution lifecycle

```mermaid
sequenceDiagram
    autonumber
    participant A as Actions worker
    participant H as Ubuntu host
    participant VM as Debian Trixie guest
    participant O as OCI container
    participant C as Actions cache and artifacts

    A->>H: Check out source and prepare host
    H->>C: Restore base image and caches
    H->>VM: Boot QEMU/KVM guest
    VM->>VM: Provision Buildah, Podman, Sequoia, and uidmap
    H->>VM: Transfer caches through SSH and zstd
    VM->>O: Load or build OCI image
    O->>O: Run signing setup and derivative-maker
    O-->>VM: Write logs and artifacts
    VM-->>H: Export artifacts and updated caches
    H->>C: Save eligible cache data
    H->>C: Upload non-cache worker artifacts
    A->>A: Shut down guest
```

### Host bootstrap

The host workflow checks out the repository at the workflow SHA, configures the
runner, and prepares virtualization dependencies.

Typical host work includes:

- Optional runner disk cleanup.
- `/dev/kvm` permission setup.
- QEMU and cloud-init package setup.
- Debian Trixie base-image cache restoration or construction.
- OCI image cache restoration.
- `approx` archive restoration.
- QEMU overlay creation and guest boot.

### Guest bootstrap

The guest receives an ephemeral SSH identity and launches through cloud-init.
Provisioning installs the tools required to assemble and execute the build
environment.

The guest synchronizes:

- Repository source and submodules.
- OCI image archive.
- `approx` package cache.
- Signing-key asset.
- Build output destination.
- VM lifecycle state.

### OCI execution

The OCI wrapper:

- Resolves absolute mounted volumes.
- Builds or restores a local Buildah image.
- Synchronizes the image into the selected container engine.
- Loads loop/NBD/kernel support as required.
- Starts a systemd-capable container.
- Executes the requested command as the container user.

### Why the guest is used

Derivative-maker builds may require:

- Loop devices.
- Partition mapping.
- Mounted block devices.
- Chroots or builders.
- Systemd-based package operations.
- Privileged image conversion tools.
- Large scratch storage.

A guest VM confines these operations behind a nested virtualization boundary.
The guest is disposable and is stopped after artifact and cache transfer.


[🔼 Back to Top](#-roadmap--navigation)

---

## Debian Guest Image Pipeline

> Reproducible, provenance-tracked **Debian 13 (Trixie)** `amd64` virtual machine base image builder and cryptographic verifier powered by upstream [Debian Cloud Team](https://debian.org) build tooling.

### Architecture & Workflow

These two scripts form a two-stage **Build → Verify** pipeline designed for automated CI/CD runners and local VM provisioning:

1. **Build Stage (`.github/scripts/build-debian-base-image.sh`)**
   * **Fetch:** Shallow-clone the pinned commit SHA from the Debian Salsa Git repository.
   * **Compile:** Build the raw image via `make image_trixie_generic_amd64`.
   * **Package:** Convert the `.raw` image to `.qcow2`, resize the virtual disk, and emit the `.qcow2.buildinfo` provenance manifest.

2. **Verify Stage (`.github/scripts/verify-debian-base.sh`)**
   * **Guard:** Validate file presence and reject symlinks or empty artifacts.
   * **Audit:** Parse the `.buildinfo` schema and verify the cryptographic `SHA-512` digest.
   * **Inspect:** Confirm QCOW2 structural invariants (`format`, `virtual-size`, no backing file) and exit `0` when ready for deployment.

### Script Comparison

| Feature | Build Script (`build-debian-base-image.sh`) | Verify Script (`verify-debian-base.sh`) |
| :--- | :--- | :--- |
| **Primary Purpose** | Compiles raw upstream image, converts to QCOW2, resizes disk, and signs metadata. | Audits file integrity, provenance metadata, checksums, and QCOW2 structure. |
| **Privileges Required** | Requires `sudo` (needed by upstream `debian-cloud-images` build & loop mounts). | Unprivileged user execution (read-only checks). |
| **Architecture Constraint** | Strictly requires an `amd64` host/runner (`dpkg --print-architecture`). | Architecture-independent (can run on any Linux host with `qemu-img`). |
| **Inputs** | Optional `CLOUD_IMAGES_REF` env var, output path, and disk size. | Required `--ref <sha>`, optional `--size`, image path, and `.buildinfo` path. |
| **Outputs** | `<image>.qcow2` and `<image>.qcow2.buildinfo`. | Verification summary line (`Verified QCOW2 ref=...`) and exit status. |

---

### 1. Base Image Builder

Automates fetching a pinned revision of `debian-cloud-images` from Debian Salsa, building the generic `amd64` Trixie image, and packaging it into a resized QCOW2 disk with reproducible build metadata.

#### Execution Lifecycle
1. **Preflight & Validation:** Enforces strict Bash safety flags (`errexit`, `nounset`, `pipefail`, `errtrace`, `inherit_errexit`), verifies host architecture is `amd64`, validates the disk size regex (`^[1-9][0-9]*[GMT]$`), and checks for required CLI tools.
2. **Revision Resolution:** Uses `CLOUD_IMAGES_REF` if provided (validating it is a 40-character hex SHA) or queries `git ls-remote` against `master` on Salsa to resolve the latest commit hash.
3. **Isolated Checkout:** Creates a temporary workspace (`mktemp -d` under `$RUNNER_TEMP`, `$TMPDIR`, or `/tmp`), performs a shallow `--depth=1` fetch of the exact commit, detaches `HEAD`, and verifies `rev-parse HEAD` matches the requested hash.
4. **Upstream Compilation:** Executes `sudo make image_trixie_generic_amd64` into an isolated `DESTDIR` and locates the generated `.raw` disk artifact.
5. **QCOW2 Conversion & Sizing:** Converts the raw image to `qcow2` via `qemu-img convert`, expands the virtual disk to the requested size (default: `75G`), runs `qemu-img check`, and transfers file ownership back to the invoking user.
6. **Atomic Finalization & Cleanup:** Computes the `SHA-512` checksum, atomically moves the temporary `.qcow2` and `.buildinfo` files into their final destinations, and purges temporary directories via an `EXIT` trap.

#### CLI Reference

| Command / Option | Description |
| :--- | :--- |
| `./build-debian-base-image.sh --resolve` | Queries upstream Salsa `master` and prints the current 40-character commit SHA. |
| `./build-debian-base-image.sh --validate` | Validates `CLOUD_IMAGES_REF` (or resolves `master`) without starting a build. |
| `./build-debian-base-image.sh [OUTPUT_QCOW2] [DISK_SIZE]` | Builds the image. Defaults to `./debian-base.qcow2` and `75G`. |
| `-h`, `--help` | Displays usage instructions and exits. |

#### Environment Variables
* `CLOUD_IMAGES_REF` *(Optional)* — A 40-character hexadecimal Git commit SHA from `debian-cloud-images`. If unset, the script dynamically resolves the latest commit on `master`.
* `RUNNER_TEMP` / `TMPDIR` *(Optional)* — Overrides `/tmp` as the parent directory for temporary build workspaces.

#### Prerequisites
* **Host:** Debian/Ubuntu `amd64` machine with `sudo` access
* **Packages:** `git`, `make`, `qemu-utils` (`qemu-img`), `coreutils` (`sha512sum`), `dpkg`

---

### 2. Base Image Verifier

Acts as an automated quality and security gate before uploading, caching, or booting a built image. It ensures the artifact has not been tampered with, truncated, or misconfigured.

#### Multi-Stage Verification Pipeline
1. **Filesystem & Symlink Guard:** Verifies that both the QCOW2 image and `.buildinfo` file exist, are non-empty (`-s`), and are regular files (`-f` and `! -L`) to prevent symlink redirection attacks.
2. **Strict `.buildinfo` Parsing:** Ensures the manifest contains **exactly 3 lines** with no duplicate or unknown keys (`CLOUD_IMAGES_REF`, `DISK_SIZE`, `SHA512`), validates regex formats, and cross-checks values against CLI expectations.
3. **Cryptographic Digest Audit:** Computes the full `SHA-512` digest of the QCOW2 binary and enforces a case-insensitive exact match against the manifest's `SHA512` entry.
4. **QCOW2 Structural & Invariant Checks:**
   * Runs `qemu-img check -f qcow2` to verify internal cluster/refcount consistency.
   * Parses `qemu-img info --output=json` with `jq` to confirm:
     * `format` is strictly `"qcow2"`.
     * `virtual-size` matches the expected IEC byte size calculated via `numfmt --from=iec`.
     * `backing-filename` is empty, guaranteeing the base image is 100% self-contained with no external dependencies.

#### CLI Reference

```bash
./verify-debian-base.sh --ref <40-char-sha> [--size <size>] [IMAGE_PATH [BUILDINFO_PATH]]
```

| Argument / Flag | Required | Default | Description |
| :--- | :--- | :--- | :--- |
| `--ref <sha>` | **Yes** | — | Expected 40-character Debian Cloud Team commit SHA. |
| `--size <size>` | No | `75G` | Expected virtual disk size (`[1-9][0-9]*[GMT]`). |
| `IMAGE_PATH` | No | `./debian-base.qcow2` | Path to the QCOW2 disk image to inspect. |
| `BUILDINFO_PATH` | No | `<IMAGE_PATH>.buildinfo` | Path to the accompanying provenance manifest. |
| `-h`, `--help` | No | — | Displays usage instructions and exits. |

#### Prerequisites
* **Packages:** `gawk`/`mawk` (`awk`), `jq`, `coreutils` (`numfmt`, `sha512sum`), `qemu-utils` (`qemu-img`)

---

### End-to-End Usage Example

```bash
# 1. Pin a specific upstream revision for deterministic builds
PINNED_SHA=$(./build-debian-base-image.sh --resolve)
echo "Building from commit: ${PINNED_SHA}"

# 2. Build a 50G base image
CLOUD_IMAGES_REF="${PINNED_SHA}" ./build-debian-base-image.sh ./artifacts/debian-trixie.qcow2 50G

# 3. Verify the resulting artifact and provenance manifest
./verify-debian-base.sh \
  --ref "${PINNED_SHA}" \
  --size 50G \
  ./artifacts/debian-trixie.qcow2
```

#### Sample `.buildinfo` Output
```ini
CLOUD_IMAGES_REF=a1b2c3d4e5f678901234567890abcdef12345678
DISK_SIZE=50G
SHA512=9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08...
```

#### Sample Verification Output
```text
=== Validate artifact presence and permissions ===

=== Parse and validate provenance metadata ===

=== Verify cryptographic SHA-512 digest ===

=== Verify QCOW2 integrity and invariants ===
No errors were found on the image.
Verified QCOW2 ref=a1b2c3d4e5f678901234567890abcdef12345678 size=50G sha512=9f86d081...
```

[🔼 Back to Top](#-roadmap--navigation)

---

## 🗂️ Repository layout

```text
.github/
├── actions/
│   ├── prepare-debian-base/
│   └── update-approx-cache/
├── scripts/
│   ├── matrix-assets/
│   │   ├── amd64/
│   │   ├── arm64/
│   │   └── bundles/
│   ├── build-debian-vm-base.sh
│   ├── verify-debian-vm-base.sh
│   ├── resolve-config.sh
│   ├── generate-matrix.sh
│   ├── resolve-version.sh
│   ├── setup-host.sh
│   ├── vm-setup.sh
│   ├── vm-provision.sh
│   ├── vm-build.sh
│   ├── vm-sync-helper.sh
│   ├── gather-artifacts.sh
│   ├── publish-release.sh
│   └── render-notes.py
└── workflows/
    ├── matrix-release.yaml
    └── container.yaml

help-steps/
└── ci-signing-setup/

oci/
├── derivative-maker-oci-bootstrap
├── derivative-maker-oci-image
├── derivative-maker-oci-run
└── README.md

media/
├── dark_logo.png
├── light_logo.png
├── runner.png
├── manifest.png
├── downloads.png
├── assets.png
└── asset_view.png
```

### Script responsibilities

| Component | Responsibility |
| :--- | :--- |
| `resolve-config.sh` | Applies defaults and event-specific overrides |
| `generate-matrix.sh` | Validates and expands JSON matrix descriptors |
| `resolve-version.sh` | Computes version and tag |
| `build-debian-vm-base.sh` | Resolves or builds the Debian guest base |
| `verify-debian-vm-base.sh` | Checks base-image provenance and integrity |
| `setup-host.sh` | Prepares the Ubuntu runner host |
| `vm-setup.sh` | Boots and coordinates the guest |
| `vm-provision.sh` | Installs guest-side dependencies |
| `vm-build.sh` | Checks out source and starts the OCI build |
| `vm-sync-helper.sh` | Transfers data and shuts down the guest |
| `gather-artifacts.sh` | Stages logs and artifacts and splits large files |
| `publish-release.sh` | Merges, signs, publishes, and rolls back |
| `render-notes.py` | Produces release notes and digest blocks |

[🔼 Back to Top](#-roadmap--navigation)

---

## ⚙️ Build Modes & Schedules

Whonix-Cloud™ Matrix uses mode/version-based concurrency groups with
`cancel-in-progress: false`. Scheduled, pushed, and manually dispatched runs
therefore do not automatically cancel each other.

| Mode | Typical trigger | Freshness | Publication | Tag behavior |
| :--- | :--- | :--- | :--- | :--- |
| `release` | Manual dispatch | Frozen by default | Yes | Immutable versioned tag |
| `nightly` | Daily schedule or manual dispatch | Current in scheduled preset | Yes | Rolling prerelease |
| `cache` | Snapshot push, weekly schedule, or manual dispatch | Frozen or current | No | No public release |

### Release mode

Production mode normally uses frozen APT sources and redistributable build
settings. The publisher refuses to overwrite an existing release tag or
release.

Key characteristics:

- A signed `<prefix>.<N>-release` tag.
- A versioned GitHub Release.
- Immutable production publication policy.
- Frozen Debian repository state where supported.
- Full artifact collection and signing setup.

### Nightly mode

The daily schedule runs at 06:00 UTC. It uses current-source settings and
updates a rolling nightly tag and prerelease assets.

Key characteristics:

- No auto-incremented production version by the normal release route.
- Rolling `nightly` tag.
- Current repository and mirror state.
- Asset replacement.
- Best-effort rollback protection.

### Cache mode

Cache runs warm package and container state:

- Frozen cache on updates to `build_sources/frozen-snapshot-timestamp`.
- Current cache every Monday at 00:05 UTC.
- Cache mode skips normal artifact collection and release publication.

```mermaid
sequenceDiagram
    participant T as Trigger
    participant W as Matrix workflow
    participant S as ci-signing-setup
    participant D as derivative-maker
    participant C as Actions cache

    T->>W: Select frozen-cache or current-cache
    W->>S: Set BUILD_MODE=cache
    S->>S: Write cache-oriented SKIP_SCRIPTS
    S-->>D: Exit before normal tag and sanity path
    W->>D: Execute package and cache stages
    D->>D: Populate approx cache
    D-->>C: Export cache when eligible
```

> [!NOTE]
> Cache mode intentionally skips release-oriented work. Cache-only success is
> not evidence that image conversion, signing, or publication passed.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🏷️ Version and tag resolution

`resolve-version.sh` expects a numeric dotted `VERSION_PREFIX`.

An optional `VERSION_OVERRIDE` must extend that prefix with a numeric suffix.

| Mode | Without override | With override |
| :--- | :--- | :--- |
| `release` | Highest matching suffix plus one | Explicit version |
| `nightly` | Highest release version, or `.1` | Explicit version |
| `cache` | Highest release version, or `.1` | Explicit version |

Only release mode normally creates a versioned `<version>-release` tag.

### Resolution example

Given:

```text
VERSION_PREFIX=18.2.4
Existing tags:
18.2.4.1-release
18.2.4.3-release
18.2.4.4-release
```

The next release is:

```text
18.2.4.5-release
```

A valid override can replace the result:

```text
VERSION_OVERRIDE=18.2.4.9
```

> [!CAUTION]
> Existing remote release tags are not overwrite targets.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🧩 Matrix Asset System

Descriptors live under:

```text
.github/scripts/matrix-assets/
├── amd64/
├── arm64/
└── bundles/
```

Every `.json` filename must match its descriptor's `id`.

### Example descriptor

```json
{
  "id": "kicksecure-lxqt-amd64-vm",
  "release_flavor": "Kicksecure-LXQt",
  "flavors_list": "kicksecure-lxqt",
  "arch": "amd64",
  "target": "virtualbox qcow2",
  "type": "vm",
  "container_engine": "podman",
  "flavor_meta_packages_to_install": "",
  "install_package_list": "",
  "derivative_apt_repository_opts": ""
}
```

### Field reference

| Field | Meaning |
| :--- | :--- |
| `id` | Stable asset slug and filename stem |
| `release_flavor` | Human-readable release label |
| `flavors_list` | derivative-maker flavor list |
| `arch` | Target architecture |
| `target` | Output target or targets |
| `type` | Build footprint type |
| `container_engine` | OCI runtime engine |
| `flavor_meta_packages_to_install` | Optional extra meta-packages |
| `install_package_list` | Optional extra package list |
| `derivative_apt_repository_opts` | Optional derivative APT flags |
| `kind` | Optional bundle classification |

### Selection behavior

- `MATRIX_ASSETS=all` expands standalone descriptors.
- Aggregate descriptors are skipped during `all` expansion.
- Named IDs must resolve uniquely.
- IDs must use lowercase slugs.
- Filename and JSON `id` must match.
- Duplicate IDs and malformed descriptors fail validation.

The generator validates:

- JSON object structure.
- Required string fields.
- Optional package fields as strings.
- Lowercase asset slugs.
- Filename-to-ID matching.
- Duplicate asset IDs.
- Exactly one matching file for named selections.
- A non-empty final matrix.

[🔼 Back to Top](#-roadmap--navigation)

---

## 📋 Matrix presets

### AMD64 standalone assets

| Asset ID | Flavors |
| :--- | :--- |
| `kicksecure-cli-amd64-vm` | Kicksecure CLI |
| `kicksecure-lxqt-amd64-vm` | Kicksecure LXQt |
| `whonix-gateway-cli-amd64-vm` | Whonix Gateway CLI |
| `whonix-gateway-lxqt-amd64-vm` | Whonix Gateway LXQt |
| `whonix-workstation-cli-amd64-vm` | Whonix Workstation CLI |
| `whonix-workstation-lxqt-amd64-vm` | Whonix Workstation LXQt |
| `whonix-lxqt-amd64-vm` | Combined Whonix LXQt |
| `cli-vm-amd64` | Combined CLI flavors |
| `lxqt-vm-amd64` | Combined LXQt flavors |

### ARM64 standalone assets

| Asset ID | Flavors |
| :--- | :--- |
| `kicksecure-cli-arm64-vm` | Kicksecure CLI |
| `kicksecure-lxqt-arm64-vm` | Kicksecure LXQt |
| `whonix-gateway-cli-arm64-vm` | Whonix Gateway CLI |
| `whonix-gateway-lxqt-arm64-vm` | Whonix Gateway LXQt |
| `whonix-workstation-cli-arm64-vm` | Whonix Workstation CLI |
| `whonix-workstation-lxqt-arm64-vm` | Whonix Workstation LXQt |
| `cli-vm-arm64` | Combined CLI flavors |
| `lxqt-vm-arm64` | Combined LXQt flavors |

### Bundle and cache assets

| Asset ID | Role |
| :--- | :--- |
| `all-amd64-kvm` | All-flavor AMD64 KVM bundle |
| `all-amd64-vm` | All-flavor AMD64 VM bundle |
| `all-virtualbox-amd64-vm` | All-flavor VirtualBox bundle |
| `frozen-cache-amd64` | Frozen package/cache warm-up |
| `current-cache-amd64` | Current package/cache warm-up |

> [!TIP]
> JSON descriptors are authoritative for exact targets and package options.
> Check the selected file before dispatching a run.

[🔼 Back to Top](#-roadmap--navigation)

---

## 💾 Multi-Layer Caching

Three cache families are independent:

| Cache | Purpose |
| :--- | :--- |
| Debian Trixie base QCOW2 | Avoid rebuilding the guest VM image |
| OCI image archive | Avoid repeating container assembly |
| `approx` package archive | Reduce repeated package downloads |

### Pinned Debian Trixie base QCOW2

The composite action:

- Resolves or validates a pinned Debian Cloud Team revision.
- Builds `image_trixie_generic_amd64`.
- Converts and resizes the image.
- Writes build metadata.
- Checks digest, size, backing-file invariant, and `qemu-img` integrity.

A copy-on-write overlay keeps the verified base image unchanged.

### Buildah OCI container image

The OCI archive key includes:

- Freshness tier.
- Target architecture.
- ISO or snapshot-related inputs.
- Relevant OCI and source configuration hashes.

The run wrapper compares the active snapshot label against the selected
freshness mode before reusing the image.

### Cumulative `approx` package repository

The worker restores a cumulative package archive. It records archive size
before and after the build and saves it again only when update eligibility and
growth thresholds are met.

```mermaid
flowchart LR
    B["Verified Debian base"] --> G["Guest build"]
    O["OCI image"] --> G
    A["approx archive"] --> G
    G --> X["Export updated data"]
    X --> E{"Update eligible?"}
    E -->|No| N["Keep restored cache"]
    E -->|Yes| T{"Minimum growth reached?"}
    T -->|No| N
    T -->|Yes| S["Save archive and prune old entries"]
```

### Cache key patterns

```text
Debian base:
debian-trixie-base-<cloud-images-sha>-<builder-input-hash>

OCI image:
oci-trixie-<freshness>-<arch>-<week-or-snapshot>-<source-hash>

approx:
approx-trixie-<freshness>-<arch>-<week>-<run-id>-<artifact-id>
```

Exact key values are assembled in workflow and action files. Review those files
for the current implementation.

> [!NOTE]
> Cache hits improve efficiency but do not replace source verification or
> independent reproduction.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🔐 Security & Signing

### Security model

| Boundary | Control | Remaining trust |
| :--- | :--- | :--- |
| Source | Workflow revision and submodule checkout | Upstream repositories and source hosting |
| Base image | Pinned revision, digest, size, and image checks | Debian Cloud infrastructure and runner |
| OCI image | Buildah assembly and snapshot labels | Base image and build inputs |
| Signing key | Repository secret and temporary keyring | Secret custody and GitHub account security |
| Release tag | Signed tag and verification | Signing-key identity |
| Download | Checksum and detached signature | Public-key trust channel |
| CI log | Public execution trace | GitHub infrastructure and log completeness |

### Credential handling

- Keep `CI_PRIVATE_KEY` in a repository secret.
- Do not place private key material in logs or artifacts.
- Review effective GitHub token permissions.
- Do not enable dirty-worktree or untagged-source allowances for production builds.
- Treat cache archives as build data.
- Protect persistent local key volumes.

> [!WARNING]
> Changes to workflow expressions, shell quoting, refs, submodules, cache keys,
> signing, device mounts, or publication logic are security-relevant and should
> receive focused review.

### Threat boundaries

The build process still depends on:

- GitHub Actions and runner infrastructure.
- GitHub cache and artifact infrastructure.
- GitHub Actions dependencies.
- Upstream Git hosts.
- Debian package mirrors or snapshot infrastructure.
- OCI base images.
- Network and DNS infrastructure.
- Maintainer signing credentials.

A pinned source reduces mutability but does not establish source trust.

### Signing setup

`help-steps/ci-signing-setup` prepares isolated container build signing and upstream policy verification without exposing production credentials to the build VM:

- Requires `RELEASE_TAG` and refuses an uncommitted worktree unless explicitly allowed.
- Generates ephemeral throwaway OpenPGP keys via `help-steps/signing-key-create` and writes `/home/user/buildconfig.d/openpgp-policy.toml` (preserving maintainer keys for commit verification).
- Writes CI overrides to `/home/user/buildconfig.d/30_ci-override.conf`.
- In `cache` mode, appends cache-oriented `SKIP_SCRIPTS` and exits before tag signing.
- In `release` and `nightly` modes, configures repo-local Git signing via `help-steps/sq-git-wrapper`, removes competing local tags on `HEAD`, signs and verifies `${RELEASE_TAG}`, runs `signing-key-test`, and runs `git_sanity_test` across the repository and submodules.

Production OpenPGP (`.asc`), Signify (`.sig`), and Git tag signatures are applied later in a separate, environment-gated publication job (`publish-release.sh`) after build artifacts leave the VM.

### Signature types

| Type | Purpose | Limitation |
| :--- | :--- | :--- |
| SHA-512 | Detects file changes | Does not authenticate the publisher |
| OpenPGP `.asc` | Authenticates with a certificate | Requires trust in the certificate |
| Signify `.sig` | Detached signature | Requires the matching public key |
| Signed Git tag | Authenticates the tagged object | Does not prove all build inputs |
| Build log | Records workflow output | Is not an independent reproduction |

> [!NOTE]
> A valid checksum does not establish key ownership. A valid signature
> establishes a cryptographic relationship to a key and still requires a trusted
> key-distribution path.

[🔼 Back to Top](#-roadmap--navigation)

---

## 📢 Artifact publishing

### Worker collection

`gather-artifacts.sh`:

- Pulls artifacts from the guest.
- Writes build logs.
- Fixes ownership.
- Writes a per-worker manifest.
- Stages release files.
- Splits files above 2000 MB into 1500M chunks.

### Merge behavior

The publish script:

- Downloads all worker artifacts.
- Filters known internal build-support keyrings.
- Separates release-note fragments.
- Deduplicates identical same-name files.
- Rejects differing same-name files.
- Renders the final release notes.

```mermaid
flowchart LR
    W["Matrix workers"] --> G["Gather and stage artifacts"]
    G --> U["Upload worker artifacts"]
    U --> D["Download all artifacts"]
    D --> F["Filter support keyrings"]
    F --> C{"Same filename?"}
    C -->|Different bytes| X["Fail publication"]
    C -->|Identical bytes| N["Deduplicate"]
    N --> R["Render release notes"]
    R --> P["Publish GitHub Release"]
```

### Production tags

In release mode:

1. The remote tag and release are checked.
2. A signed tag is created and pushed.
3. The GitHub Release is created.
4. Assets are uploaded.
5. A failed release attempts tag and release cleanup.

### Nightly tags

In nightly mode:

1. An existing tag is backed up to a run-specific ref.
2. The nightly tag is signed and force-updated.
3. Existing assets are replaced.
4. Stale assets are removed.
5. Failure attempts tag restoration or deletion.

> [!NOTE]
> Rollback is best-effort. Git refs and GitHub Releases are separate API
> operations, so a failure can occur between them.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🧾 Workflow inputs

| Input | Type | Default |
| :--- | :--- | :--- |
| `build_mode` | Choice | `release` |
| `matrix_assets` | String | `cli-vm-amd64 kicksecure-lxqt-amd64-vm whonix-lxqt-amd64-vm` |
| `version_prefix` | String | Repository variable fallback |
| `version_override` | String | Empty |
| `release_name` | String | `Production Release:` |
| `freshness` | Choice | `frozen` |
| `allow_untagged` | Boolean | `false` |
| `allow_uncommitted` | Boolean | `false` |
| `remote_derivative_packages` | Boolean | `false` |
| `dist_build_redistributable` | Boolean | `true` |
| `cleanup` | Boolean | `false` |
| `debfullname` | String | `tabletseeker-ci` |
| `debemail` | String | `tabletseeker-ci@github.com` |

### Secrets and variables

| Name | Type | Purpose |
| :--- | :--- | :--- |
| `CI_PRIVATE_KEY` | Environment secret | Production OpenPGP signing key (`publish-release.sh`) |
| `CI_SIGNIFY_PRIVATE_KEY` | Environment secret | Production Signify private key (`publish-release.sh`) |
| `CI_SIGNIFY_PUBLIC_KEY` | Environment secret | Production Signify public key (`publish-release.sh`) |
| `GITHUB_TOKEN` | Automatic token | Cache, tag, and GitHub Release operations |
| `DEFAULT_VERSION_PREFIX` | Repository variable | Default numeric version family |

### Event overrides

Scheduled and push events apply profile overrides. A dispatch input does not
necessarily override those presets.

| Event | Result |
| :--- | :--- |
| Push to snapshot timestamp path | Frozen cache |
| `0 6 * * *` | Nightly |
| `5 0 * * 1` | Current cache |
| Manual dispatch | Explicit build mode and inputs |

[🔼 Back to Top](#-roadmap--navigation)

---

## 🛠️ Local Building & Operations

The OCI wrapper can run on a Debian Trixie workstation.

### Install dependencies

```sh
sudo apt-get update
sudo apt-get install -y \
  git qemu-system-x86 qemu-utils cloud-image-utils \
  podman buildah uidmap sq sequoia-git signify-openbsd
```

### Clone and build

```sh
git clone --recurse-submodules \
  https://github.com/tabletseeker/whonix-cloud.git
cd whonix-cloud
```

```sh
./oci/derivative-maker-oci-run -- \
  ./derivative-maker \
  --flavor whonix-gateway-lxqt \
  --target qcow2 \
  --type vm
```

### Engine and freshness

```sh
ENGINE=podman BUILD_FRESHNESS=frozen \
  ./oci/derivative-maker-oci-run -- \
  ./derivative-maker <build-arguments>
```

Set `BUILD_FRESHNESS=current` only when intentionally accepting mutable source
state.

### Persistent volumes

| Option | Purpose |
| :--- | :--- |
| `--binary-volume` | Build artifacts and logs |
| `--cacher-volume` | `approx` package cache |
| `--key-volume` | Sequoia local key storage |
| `--gnupg-volume` | GnuPG keyring storage |

> [!CAUTION]
> Protect persistent signing-key volumes and do not reuse them for untrusted
> builds.

Example:

```sh
./oci/derivative-maker-oci-run \
  --binary-volume "$HOME/whonix-binary" \
  --cacher-volume "$HOME/whonix-cache" \
  --key-volume "$HOME/whonix-sequoia" \
  --gnupg-volume "$HOME/whonix-gnupg" \
  -- ./derivative-maker <build-arguments>
```

All custom volume paths must be absolute and must not contain colons.

### Alternative engines

The wrapper may be used with supported OCI engines, such as Podman or Docker,
by setting `ENGINE`:

```sh
ENGINE=docker ./oci/derivative-maker-oci-run -- \
  ./derivative-maker <build-arguments>
```

Engine support depends on host tooling, privileges, and device access.

### Multi-architecture building

The OCI image script is architecture-aware. Set the target architecture before
launching:

```sh
TARGET_ARCH=arm64 \
  ./oci/derivative-maker-oci-run -- \
  ./derivative-maker <build-arguments>
```

Cross-architecture builds may require QEMU binfmt support.

### Operations runbook

#### Validate a matrix descriptor

```sh
MATRIX_ASSETS="kicksecure-lxqt-amd64-vm" \
GITHUB_OUTPUT=/dev/stdout \
  ./.github/scripts/generate-matrix.sh
```

#### Expand standalone assets

```sh
MATRIX_ASSETS=all \
GITHUB_OUTPUT=/dev/stdout \
  ./.github/scripts/generate-matrix.sh
```

#### Warm a cache manually

Run the Whonix Cloud Matrix workflow with:

- `build_mode`: `cache`
- `matrix_assets`: `current-cache-amd64` or `frozen-cache-amd64`
- Matching freshness

#### List caches

```sh
gh cache list --repo tabletseeker/whonix-cloud
```

#### Resolve a Debian cloud-image revision

```sh
./.github/scripts/build-debian-vm-base.sh --resolve
```

#### Review a release build

Record:

- Workflow URL and commit SHA.
- Build mode and trigger.
- Matrix asset IDs.
- Architecture and targets.
- Freshness.
- Worker logs.
- Per-worker manifests.
- Signature and checksum verification.
- Published asset list.

#### Local cleanup

```sh
gh cache delete CACHE_NAME --repo tabletseeker/whonix-cloud
```

Remove VM scratch or mount data only after confirming it is not in use.

[🔼 Back to Top](#-roadmap--navigation)

---

## 🧰 Troubleshooting & Contributing

| Symptom | Likely area | Next check |
| :--- | :--- | :--- |
| Unsupported schedule | Event routing | Compare schedule values |
| Empty matrix | Dispatch input | Inspect resolved `matrix_assets` |
| Invalid descriptor | JSON/schema | Run `generate-matrix.sh` locally |
| Filename mismatch | Descriptor ID | Match `<id>.json` |
| Duplicate asset | Descriptor tree | Search for duplicate IDs |
| Invalid version | Dispatch input | Validate dotted prefix and suffix |
| KVM unavailable | Host setup | Inspect `/dev/kvm` |
| Base verification fails | Cloud image/cache | Inspect buildinfo and `qemu-img check` |
| Guest SSH unavailable | VM/cloud-init | Inspect QEMU and SSH logs |
| OCI rebuild repeats | Label/cache key | Compare freshness and cache inputs |
| Signing key missing | Secret or email | Verify key identity without printing it |
| Dirty worktree | Source state | Inspect Git status |
| No artifacts | Output path/build | Inspect derivative-maker logs |
| Conflicting files | Matrix outputs | Determine why workers differ |
| Release tag exists | Version/release state | Select a new release version |
| Cache not saved | Eligibility/growth | Check before/after sizes |
| Nightly rollback | Tag or API operation | Inspect remote tag and rollback ref |

### Host diagnostics

```sh
ls -l /dev/kvm
qemu-system-x86_64 --version
qemu-img info build-work.qcow2
qemu-img check build-work.qcow2
```

Inspect QEMU and SSH logs before restarting or replacing the guest.

### Guest diagnostics

```sh
cloud-init status --wait
podman info
buildah info
qemu-img --version
df -h
journalctl -b
```

### Cache diagnostics

Check:

- Restored archive path.
- Archive file size.
- Cache key prefix.
- ISO week.
- Snapshot input.
- Actions cache eligibility.
- Before/after byte counters.
- Growth threshold.

### Matrix diagnostics

```sh
MATRIX_ASSETS=all GITHUB_OUTPUT=/dev/stdout \
  ./.github/scripts/generate-matrix.sh
```

For a named test:

```sh
MATRIX_ASSETS=kicksecure-lxqt-amd64-vm GITHUB_OUTPUT=/dev/stdout \
  ./.github/scripts/generate-matrix.sh
```

### Artifact diagnostics

Confirm:

- `release-staging/` exists.
- It contains at least one file.
- Ownership was changed to the runner.
- The build log is present if expected.
- Large files were split.
- Worker note files have valid names.
- Same-name assets do not differ between workers.

### Publishing diagnostics

Confirm:

- `CI_PRIVATE_KEY` imports successfully.
- Git identity and signing key resolve.
- The remote release tag state is correct.
- The release title is valid.
- Asset filenames are unique.
- `gh` authentication succeeds.
- Release rollback refs exist if a nightly was previously published.

### Contributing

Read `CONTRIBUTING.md` and applicable upstream contribution policies before
submitting changes.

- Describe the defect or operational problem.
- Determine whether it belongs upstream or in orchestration.
- Keep changes narrowly scoped.
- Validate descriptors and shell syntax.
- Review permissions and secret exposure.
- Review cache invalidation.
- Review tag, release, and rollback behavior.
- Update documentation for changed behavior.
- Include the tested commit and commands in the pull request.

### Change review checklist

- JSON descriptors validate.
- Shell scripts preserve `errexit`, `nounset`, and `pipefail` behavior.
- Workflow expressions use supported types.
- Secret values never appear in logs.
- Cache keys invalidate the intended content.
- Matrix workers do not overwrite unrelated state.
- Release collisions remain fail-closed.
- Nightly rollback behavior remains recoverable.
- README instructions match implementation.
- Upstream changes are clearly identified.

> [!IMPORTANT]
> Contribution policies and legal agreements may differ between upstream
> organizations. Read current linked policies directly.

[🔼 Back to Top](#-roadmap--navigation)

---

## ❓ Frequently asked questions

<details>
<summary><strong>Does a successful workflow prove reproducibility?</strong></summary>

Not immediately. A successful run demonstrates that the workflow completed under its
recorded configuration. Independent rebuilds and byte comparisons are needed
for a reproducibility claim.

</details>

<details>
<summary><strong>Why use a VM and an OCI container?</strong></summary>

The VM separates runner-host operations from low-level guest builds. The OCI
container provides a packaged derivative-maker environment. They address
different isolation and provisioning concerns.

</details>

<details>
<summary><strong>Why are large files split?</strong></summary>

The staging script splits sufficiently large files to accommodate upload
limits. Reassemble every chunk before verification and extraction.

</details>

<details>
<summary><strong>What does <code>MATRIX_ASSETS=all</code> mean?</strong></summary>

It expands standalone JSON descriptors while skipping recognized
aggregate/bundle descriptors.

</details>

<details>
<summary><strong>Why does cache mode have no release?</strong></summary>

Cache mode warms package and container state. It intentionally skips normal
release publication. If cache publication is requested it will be added.

</details>

<details>
<summary><strong>Can a nightly image be used as production?</strong></summary>

Nightly images are rolling development and integration artifacts. Use a
versioned production release when a stable point release is required.

</details>

<details>
<summary><strong>Can the OCI engine be changed?</strong></summary>

The wrapper supports alternative OCI engines subject to local availability and
privilege requirements. Review `oci/README.md` before changing engines.

</details>

<details>
<summary><strong>How do I verify which source revision was built?</strong></summary>

Compare the workflow run SHA, build manifest, selected matrix descriptor,
fetched tags, submodule state, and upstream source revision recorded by the
build.

</details>

<details>
<summary><strong>Where should I ask a question or report a problem?</strong></summary>

Use [GitHub Discussions](https://github.com/tabletseeker/whonix-cloud/discussions)
for questions and
[GitHub Issues](https://github.com/tabletseeker/whonix-cloud/issues) for
reproducible defects. Never include private keys or tokens.

</details>

[🔼 Back to Top](#-roadmap--navigation)

---

## Credits 🥇

**Huge** thanks to **Patrick** aka @adrelanos and his awesome team for `derivative-maker` and their pioneering work on security-hardened Debian derivatives, as well as the **Debian Cloud Team** for `debian-cloud-images`!

🎉 ArrayBolt3 HulaHoopWhonix, Mycobee, velnias75, GavinPacini, Algernon-01, JasonJAyalaP, onions-knight, coquizen. Karim13014, HulaHoop0, unman, alisa-rend, JeremyRand 🎉

**Please support the original project!**

- [derivative-maker](https://github.com/adrelanos/derivative-maker)
- [Kicksecure](https://www.kicksecure.com/)
- [Whonix](https://www.whonix.org/)
- [Debian Cloud Images](https://cloud.debian.org/images/cloud/)

## Coffee Break ☕

This CI infrastructure and fork will be maintained for the foreseeable future. Any support is appreciated.

Bitcoin Address: `bc1qxaf820c6zynvlqv62xkyucd654e8j2xqxc4nmw`

 <img src=https://i.postimg.cc/BbxdX478/Screenshot-2026-06-22-11-58-33.png width=10% height=10%>

## Community 🤝

For questions, feature requests, build logs, or general discussion, head over to the Discussions section:

https://github.com/tabletseeker/whonix-cloud/discussions

[🔼 Back to Top](#-roadmap--navigation)
