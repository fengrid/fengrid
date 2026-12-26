# syntax=docker/dockerfile:1
#
# Fengrid Windows builder — windows-arm64. FAIL-FAST STUB (unimplemented path).
#
# The wheel story is RESOLVED (2026-12-26, #175): PySide6 6.9.3 publishes
# Windows ARM64 wheels and CI builds this target natively on the
# windows-11-arm hosted runner via build-windows.ps1. This stub only covers
# the optional containerized path (never used in CI — hosted ARM runners
# have no Windows containers); it fails with a pointer rather than a cryptic
# error. Replacing it with a real arm64 builder image (windows-x64.Dockerfile
# adjusted for the arm64 python installer) is follow-up work, not CI-critical.
FROM mcr.microsoft.com/windows/servercore:ltsc2022
SHELL ["powershell", "-Command", "$ErrorActionPreference='Stop';"]
RUN Write-Host 'ERROR: the containerized windows-arm64 builder is not implemented — CI builds this target natively (build-windows.ps1 on windows-11-arm, #175). To containerize, copy windows-x64.Dockerfile and adjust for the arm64 python installer. See docs/architecture/0001-qt6-rewrite.md (risks).'; exit 1
