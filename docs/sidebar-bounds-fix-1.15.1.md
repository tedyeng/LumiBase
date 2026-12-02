# Sidebar bounds correction — 1.15.1

Cause: the center's top and bottom single-row toolbars exported their combined intrinsic minimum width through the plain three-column HStack. The outer centered ZStack then placed the oversized layout partly outside the window. This cut off the left sidebar's headings, icons and selected-row background together; adding sidebar padding would not fix the cause.

Fix: wrap complete toolbar groups into extra rows when space is constrained. Keep both side panels, all filter/sort/zoom controls and the photo workspace available. No photo input, hold, RAW rendering, scoring, keyboard routing, or persisted preference code changed.

Evidence:
- Original hosted layout: left x = -99.5 at requested 900pt, -65.5 at 1100pt. Regression went RED before the production patch (10 failed bounds assertions).
- Final hosted matrix: 900/1100/1600pt, Library/Develop, Grid/Loupe and all four sidebar visibility combinations; panel containment, >=280pt workspace and actual NSTextField bounds pass. Explicit host sizes avoid AppKit screen clamping. Native backing scale was 2; a physical 1x screen was not available.
- Native cached-display image sidebar-host-900.png visually inspected: complete headings/icons, selected-row inset, no panel/control overlap; toolbar groups wrap. These are hosted pixels, not packaged compositor screenshots.
- Packaged isolated app: 900pt and actual 1024pt windows, 30 title/icon/control AX bounds checked per window, zero out-of-window bounds. Fourteen workspace controls additionally checked within the center column. Requested 1600pt native resize was clamped by this session's 1147pt display; 1600pt is verified by the explicit hosted matrix, not by the packaged visible window.
- Final full suite: 295 tests, 48 skipped, zero failures, with LUMIBASE_JPEG_ROI_HELPER set to the signed packaged helper. Earlier runs retained the already-known held rapid-selection intermittent failures; targeted retry and final full run pass. Existing compiler warnings remain.
- Screen capture was unavailable: screencapture could not create an image and computer-use returned a 0x0 image with valid AX data. No packaged compositor screenshot is claimed.

Build: isolated arm64 Release, CFBundleShortVersionString 1.15.1, bundle ID com.lumibase.sidebarboundsfix.local. Both app and JPEG ROI helper are ad-hoc signed. Prior FastLibrary/NavigationFix artifacts were not overwritten. Test-owned process only; no source photos or existing app preferences intentionally modified. No push or PR.
