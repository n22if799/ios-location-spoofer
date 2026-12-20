# Location Spoofer - iOS Location Spoofing Tool

## Project Overview
Fork of acheong08/ios-location-spoofer, backported from Joy-cwz/ios-location-spoofer with fixes and feature improvements
while reverting the rebranding back to "Location Spoofer" with English UI.
Extended with: Apple-only proxy scope, Saudi upstream proxy (direct goproxy injection),
bundled static CA + share-sheet profile install, cell tower spoofing, MITM/exposure self-tests.

## Tech Stack
- Swift / SwiftUI / iOS native
- MapKit + CoreLocation
- Network Extension (VPN)
- Go (goproxy) via gomobile c-archive
- XcodeGen (project.yml)
- GitHub Actions cloud build → unsigned IPA published to Releases

## Key Files
- App/ContentView.swift — Entry point (routes to FirstSetupView or MapHomeView)
- App/MapHomeView.swift — Main map interface (spoofing + status + favorites + manual coordinates)
- App/FirstSetupView.swift — First-time setup (VPN auth → share-sheet CA profile → trust)
- App/CABundle.swift — Bundled static CA (PEM/key/DER) shared with tunnel via App Group
- App/CertificateInstaller.swift — Builds .mobileconfig from bundled CA (no VPN/Safari)
- App/MitmTest.swift — Definitive MITM test (detects Apple trustd pinning per device)
- App/ExposureCheck.swift — Exposure self-check + detection estimate
- App/SelfTest.swift — PASS/FAIL runtime checks
- App/ProxyTester.swift — Tests Saudi upstream proxy exit country (own relay port 8891)
- App/UpstreamRelay.swift — Local CONNECT relay with Basic auth (app-side testing)
- App/CoordinateConverter.swift — GCJ-02/WGS-84 coordinate conversion
- App/LocationConfiguration.swift — Coordinates + proxy scope + upstream proxy config
- App/SpoofingState.swift — Spoofing state machine (off/pending/on/failed)
- App/DiagLog.swift — Diagnostics log collector
- App/SettingsView.swift — Settings + diagnostics panel
- Tunnel/PacketTunnelProvider.swift — Proxy settings by scope + upstream wiring
- Tunnel/GoLocationSpoofer.swift — Go library wrapper (startProxy with upstream)
- GoSpoofer/main.go — WLOC MITM: WiFi + cell tower rewrite, upstream injection, loopback cert server
- Resources/Info.plist — App display name "Location Spoofer", ATS exception
- project.yml — XcodeGen config (bundle id: dev.duti.location-spoofer, unit-test target)
- .github/workflows/ipa.yml — CI build → unsigned IPA → Releases (with full-log failure diagnostics)
- .github/workflows/gen-ca.yml — CA generation (already run; static CA bundled)

## Editing Rules
- This is a Swift project, prefer sed for text replacement to avoid Edit tool issues
- For large changes, use Write tool to overwrite entire files
- All user-visible text is in English
- Do not modify Tunnel/ and GoSpoofer/ core logic unless necessary
- Commit then push together to reduce build count
