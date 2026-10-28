# OpenSLA

A native macOS resin slicer for the Anycubic Photon P1, designed for Apple silicon and responsive model preparation.

The project is currently in planning. No application or printer integration has been implemented yet. See [PLAN.md](PLAN.md) for the architecture, compatibility research, and implementation milestones.

## Planned workflow

- Import STL, OBJ, FBX, STEP, and 3MF models.
- Transform, orient, and arrange parts using Blender-style viewport navigation.
- Generate supports and paint support additions or exclusions without blocking interaction.
- Slice, inspect the exported layers, and transfer jobs to the printer over the local network.
- Manage material profiles with source history and personal calibration.

The initial target is single-vat Photon P1 printing on M4 and M5 Pro Macs. The proposed stack combines SwiftUI/AppKit, Metal, and a C++ resin engine based on a verified SLA-capable PrusaSlicer release.

## Development and distribution

The working folder and Git repository stay in Dropbox. Git history is pushed to the private [OpenSLA repository](https://github.com/robbietilton/OpenSLA). Finish Git operations and allow Dropbox to sync before switching Macs.

Signed and notarized builds will be distributed through GitHub Releases, with Sparkle automatic updates. The private update authentication path will be verified before release.

The intended direction is open source. The plan recommends AGPL-compatible licensing to support the proposed engine dependencies; the exact license and dependency notices will be established when those dependencies are integrated. The GitHub repository remains private unless explicitly changed by its owner.

Build output, credentials, personal models, and generated print jobs are excluded from Git. Use `LocalModels/` and `PrintJobs/` for local assets; reviewed, redistributable test fixtures can be tracked separately.
