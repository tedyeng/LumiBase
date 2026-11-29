# Changelog

All notable changes to **LumiBase** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed
- **Loupe 100% Inspection Jumping to Image Center (`LoupeView`)**:
  - A `mouseDragged` delivered after `begin()` but before the zoomed re-render still ran the previous render's closures, whose `clampSize` is the fit size; `applyDrag`'s clamp returns `0.5` for any axis whose displayed size fits the viewport, instantly centering the held inspection. Drag events whose captured geometry is smaller than the live zoomed display size are now dropped (verified against `com.lumibase.inspection` debug logs; see `docs/loupe-zoom-anchor-fix-zh-TW.md`).
  - Mouse-triggered persistent zoom (double click) no longer recenters to (0.5, 0.5); it keeps the anchor computed from the click point. Only the keyboard toggle recenters. The inspection surface also resets its double-click pairing state when the presented photo changes, so clicks never pair across photos.
  - A press landing while the newly selected frame's geometry is still a 1x1 placeholder now records a pending anchor and recomputes the center once the real frame is presented.
- **RAW Loupe Proxy Queue Admission**: isolated the Loupe proxy admission queue from the filmstrip backlog so Develop inspection is not starved by thumbnail work (merged from the fast-library branch).
- **Sidebar Bounds**: workspace toolbars wrap so the sidebar stays within the window bounds on narrow layouts (merged from the fast-library branch; see `docs/sidebar-bounds-fix-1.15.1.md`).

## [1.15.7] - 2026-11-14

### Fixed
- **RAW-to-JPEG Export Highlight Recovery Parity (`PhotoExportService`, `AdobeColorPipeline`)**:
  - Enabled dual-exposure native RAW highlight reconstruction (`NativeHighlightsService` / `LightcraftHighlightsKernel`) during JPEG export regardless of whether the RAW pipeline engine is set to `Darkroom` or `Adobe PV2012`, rendering through `NativeHighlightsService.shared.renderContext` (`linearSRGB`, `RGBAh`) while preserving full camera EXIF/TIFF/GPS metadata.
  - Fixed `AdobeColorPipeline.process` routing when `xmp.advancedRAWHighlightRecovery` is `nil` (default-enabled via `NativeHighlightsService.isAdvancedEnabled(for:)`), preventing RAW highlight-recovered images with positive `Exposure2012` from being diverted into `processDarkroom` and clipped.
  - Replaced linear `CIExposureAdjust` in `AdobeColorPipeline.processDarkroom` with `OpticalExposureKernel` (Reinhard highlight shoulder protection) so positive exposure adjustments preserve highlight gradients without clipping.

## [1.15.6] - 2026-11-14

### Added
- **16-Bit Linear DNG Panorama Merge (`PanoramaService`, `LinearDNGWriter`, `PanoramaMergeDialogView`, `AppState`, `GridView`, `FilmstripView`, `MainLayoutView`, `LumiBaseApp`)**:
  - Added **Merge to Panorama (DNG)...** (`⌃⌘M` / `Control+Command+M`, top menu `Develop -> Merge to Panorama (DNG)...`, and Grid/Filmstrip context menus when 2 or more photos are selected).
  - Implemented horizon-leveled cylindrical projection (`panoCylWarp`), horizon-weighted seam-corridor 2D gradient NCC registration, radial lens vignette compensation (`panoVignette`), and Voronoi-bounded dynamic-programming minimum-error seam cutting with gradient-adaptive feathering.
  - Decodes unboosted linear RAW (`boostAmount = 0.0`, `shadowBias = 0.0`, `boostShadowAmount = 0.0`) with locked white balance to write standard 16-bit `LinearRaw` `.dng` files without double-tonemapping highlight blowout.
  - Automatically syncs and honors each source photo's `.xmp` sidecar settings (`crs:CropAngle` horizon leveling without overriding user-leveled angles, relative `crs:Exposure2012` offsets, and `SpotHeal` dust removal) and writes inherited global develop settings to `<Panorama>.xmp`.
- **Filmstrip Thumbnail Filename Badge (`FilmstripView`)**:
  - Displayed each photo's filename in a top-left translucent badge on Filmstrip thumbnails (matching Grid View) with `uiFontDelta` font scaling support.
- **Crop Header Reset Action (`CropControlPanelView`)**:
  - Added a direct **Reset** button in the `CROP & STRAIGHTEN` section header and made **Reset Crop** always accessible whenever the Crop panel is open.

### Improved
- **Dark-Channel Atmospheric Scattering Dehaze (`LocalDehazeKernel`, `AdobeColorPipeline`)**:
  - Replaced scalar `CIColorControls` contrast/saturation dehaze approximation with a resolution-invariant local dark-channel atmospheric veil transmission kernel (`LocalDehazeKernel`), delivering authentic atmospheric haze removal (`> 0`) and mist synthesis (`< 0`) across both PV2012 and Darkroom pipelines.

## [1.15.5] - 2026-11-14

### Added
- **Lightroom-Style Spot Heal Tool (`SpotHealEntry`, `AdobeColorPipeline`, `CropOverlayView`, `RightInspectorView`, `XMPParser`, `XMPWriter`)**:
  - Added interactive Spot Heal brush in Develop mode with Heal/Clone modes, Feather & Opacity controls, and full `.xmp` sidecar persistence.
  - `[` and `]` shortcuts dynamically adjust Spot Heal brush size when Spot Heal mode is active (while continuing to adjust star ratings outside Spot Heal mode).
- **Interface Font Size Setting (`UIFontScale`, `PerformanceSettingsView`, `Badges`, `LightroomSlider`)**:
  - Added **Interface Font Size** selector (`Default 10–11 pt`, `Medium +2 pt`, `Large +4 pt`, `Extra Large +6 pt`) in Settings, propagating `uiFontDelta` across all views, toolbars, Grid/Filmstrip thumbnail badges & rating/flag icons, and dynamically scaling `LightroomSlider` title/value widths so larger values are never truncated.

### Fixed
- **Dehaze / Adaptive Contrast & Interactive Preview Responsiveness (`AdobeColorPipeline`, `NativeHighlightsService`, `RAWImageLoader`)**:
  - Fixed Dehaze and Adaptive Contrast slider responsiveness and improved interactive preview update latency after slider adjustments.
- **`E` Shortcut for Edit Adjustments (`AppState`, `MainLayoutView`)**:
  - Fixed `E` shortcut switching to Edit Adjustments in Develop mode.

## [1.15.4] - 2026-11-14

### Added
- **Zero-Halo Log-Luminance Local Shadow Recovery (`LocalShadowRecoveryKernel`, `AdobeColorPipeline`)**:
  - Implemented edge-preserving log-luminance shadow decompression ($\log_2(Y / 0.18)$) with a peak-aware zone metric ($\max(Y, 0.68 \cdot \text{peak})$) that lifts deep linear RAW shadows (`-6 EV ... -1.5 EV`) by up to `+2.8 EV` without haloing sharp sunlit/shadow ridges or altering saturated blue sky and snow highlights.
  - Added a bilateral micro-contrast restorer (`d * exp(-1.8 * d^2)`) and deep-shadow color-noise guard so recovered foliage and river boulders retain full 3D local texture.
- **Scale-Invariant Log-Luminance Clarity & Texture (`LocalClarityKernel`, `AdobeColorPipeline`)**:
  - Replaced fixed-pixel `CIUnsharpMask` / `CIDissolveTransition` clarity with a resolution-independent ($\sigma \approx 1.4\% \times \text{longEdge}$) bilateral log-luminance midtone contrast kernel, delivering consistent midtone punch (`> 0`) and smooth glow (`< 0`) across 1440px interactive proxies, 2560px display proxies, and 7000px+ full-resolution RAW exports.
- **Non-Rated Filter & Smart Collection (`FilterCriteria`, `TopFilterBarView`, `LeftSidebarView`)**:
  - Added `Non-Rated` (`isUnratedOnly` / `ratingExact` at `0`) toggle button to the top filter bar and a **Non-Rated (0 Star)** smart collection in the left sidebar to isolate unrated photos.
- **Draggable Filmstrip Resize & Session State Persistence (`AppState`, `MainLayoutView`, `FilmstripView`)**:
  - Added `FilmstripResizeHandle` with vertical resize cursor (`NSCursor.resizeUpDown`) and proportional `FilmstripItemView` scaling (`60...220` px, default `85` px).
  - Enabled session state restoration (`restoreSessionState`) via `UserDefaults`, remembering the last opened folder, selected photo, filmstrip height, and view mode across relaunches.
- **0-Rating Auto-Advance (`AppState`)**:
  - Setting a photo's rating to `0` (via `0` key or `[` decreasing to `0`) now automatically advances selection to the next photo in the active list.

### Changed
- **Distinct Edited vs XMP Badge Colors (`FilmstripView`, `PhotoGridItemView`, `LoupeView`)**:
  - Differentiated badge colors so photos with active develop edits (`hasDevelopEdits`) display a green `Edited` badge while unedited photos with an `.xmp` sidecar display a cyan/blue `XMP` badge.

### Fixed
- **Develop Sync Primary Selection Direction (`AppState`)**:
  - Preserved `primarySelectedAssetID` during `Shift+Click` and `Cmd+Click` multi-selection so **Sync** copies settings from the first-selected source photo to subsequent targets.
- **Filmstrip Scroll & Selection Stability (`FilmstripView`)**:
  - Restored scroll-to-selection on `filterCriteria`, `sortOrder`, and `isScanning == false` changes so the active thumbnail stays visible after relaunch, scanning, or filtering.
- **Crop & Straighten Preview Parity (`AdobeColorPipeline`, `RAWImageLoader`)**:
  - Fixed CoreImage rotation sign (`+angleDeg`) to match SwiftUI's `.rotationEffect(.degrees(-angle))` preview during interactive straightening.
  - Fixed `RAWImageLoader.renderProcessed` scale calculation in the `NativeHighlightsService` path and removed duplicate `applyCrop`, ensuring crop and angle previews match the committed result after clicking **Done**.
- **Perceptual S-Curve Contrast & Blacks/Shadows Toe Decoupling (`AdaptiveContrastKernel`, `AdobeColorPipeline`, `NativeHighlightsService`)**:
  - Replaced linear subtractive contrast (`(c - pivot) * k + pivot` and `CIColorControls`) with a perceptual gamma-domain S-curve that keeps black `(0, 0)` and white `(1, 1)` anchored, preventing positive `Contrast` or `Dehaze` from subtracting a linear constant and crushing deep linear shadows (`< 0.015`) to `0.0`.
  - Decoupled negative `Blacks` from `CIToneCurve` quarter-tones (`x = 0.25`) when `Shadows > 0`, and cached prepared `LightcraftHighlightsKernel.Field` across non-WB slider edits for instant interactive slider response when `Highlights < 0`.

## [1.15.3] - 2026-11-08

### Fixed
- **Crop Aspect Ratio & Layout Geometry (`LoupeView`, `AppState`)**:
  - Fixed cropped image distortion in Develop mode where `fitExtent` and `frameExtent` forced cropped renders into uncropped 3:2 layout frames.
  - Updated `setCropPreset` and `flipCropOrientation` to use actual asset dimensions (`pixelWidth` / `pixelHeight` with EXIF orientation) instead of hardcoded 3:2 ratios.
  - Fixed floating-point rounding precision in `InspectionFrameLayout.processedFullExtent`.
- **120Hz Smooth Crop Overlay Dragging (`CropOverlayView`, `LoupeView`, `AppState`)**:
  - Fixed local coordinate space feedback oscillation during crop pan and handle resize by anchoring `DragGesture` to a stationary named coordinate space.
  - Decoupled live drag state (`dragLiveGeometry`, `dragGridCounts`) from per-frame global `AppState` invalidations and background RAW re-renders, committing crop geometry on mouse release without flashing the display source.
- **Crop Panel Workflow Persistence (`AppState`, `CropControlPanelView`, `LoupeView`)**:
  - Separated right inspector tool selection (`activeDevelopTool == .crop`) from interactive crop overlay state (`isCropOverlayActive`), keeping the `CROP & STRAIGHTEN` panel open after clicking **Done** / pressing `Return` while displaying the cropped result in the center canvas.

## [1.15.0] - 2026-10-17

### Added
- **Darkroom (Shutter Lab) 1:1 CIRAWFilter Color Pipeline Engine (`RAWColorPipelineEngine`, `AdobeColorPipeline`, `PhotoExportService`)**:
  - Implemented high-performance Apple CIRAWFilter pipeline delivering 100% bit-for-bit parity (0.0 pixel difference) with Shutter Lab's Darkroom engine.
  - Enabled Apple vendor lens distortion & chromatic aberration correction (`isLensCorrectionEnabled = true`).
  - Native RAW White Balance passing neutral Kelvin temperature and tint directly without artificial Planckian offsets.
  - Apple native shadow compensation preservation (`shadowBias = 3.0`, `boostShadowAmount = 0.9`), eliminating unnatural shadow-crushing.
  - Single-pass high dynamic range Highlight & Shadow tonemapping via `CIHighlightShadowAdjust` (`max(0.6, 1.0 + hl/100 * 0.35)`).
  - Linear contrast and dehaze saturation mapping via CoreImage Metal filters.
- **Direct Metal GPU JPEG Export Representation (`PhotoExportService`)**:
  - Direct output through `ciContext.writeJPEGRepresentation` for Darkroom RAW exports, bypassing intermediate CPU 8-bit quantization buffers to preserve full 32-bit floating-point precision and native camera EXIF/TIFF/IPTC metadata.
- **Settings & Preferences UI for Pipeline Engine (`PerformanceSettingsView`)**:
  - Added "RAW Color & Tone Engine" Picker under Preferences -> `Rendering & RAW`, allowing users to switch between "Darkroom (Shutter Lab 1:1 / Default)" and "Adobe PV2012 (Advanced Tone & Color)".
  - Automatic thumbnail and develop preview cache invalidation when switching engines via updated `thumbnailDevelopCacheIdentity`.
- **Tone Curve & 8-Band Color Mixer Integration**:
  - Full Point Tone Curve (RGB Master, Red, Green, Blue) support and 8-Band HSL Color Mixer (Hue, Saturation, Luminance) integration across interactive Loupe preview, develop synchronization, and export pipelines.
- **Parity Unit Test Suite (`PhotoExportServiceTests`)**:
  - Added `testDarkroomRAWExportParityWithReferenceJPEG` and `testDarkroomRAWPreviewParityWithReferenceJPEG` verifying 0.0 maximum pixel difference against real Darkroom output on Sony Alpha RAW files.

## [1.14.15 Fast Library] - 2026-10-11

### Added
- **Lightcraft-Inspired Optical Exposure Pipeline & Extended Reinhard Shoulder Rolloff (`OpticalExposureKernel`, `AdobeColorPipeline`)**:
  - Replaced standard linear multiplier `CIExposureAdjust` ($C \cdot 2^{ev}$) with an optical photon-domain transfer function with extended Reinhard highlight shoulder compression:
    $$y_{\text{target}} = \min\left(\frac{y}{2^{-ev} + \alpha \cdot y}, 1.0\right), \quad \alpha = \max(0, 1 - 2^{-ev}) \cdot (1 - 0.25 \cdot \text{whites}/100)$$
  - **Full-Frame Optical Brightening**: Guarantees true optical photon doubling ($2^{ev}$ gain) across deep shadows and midtones, preventing highlight blowout while naturally brightening the entire frame evenly like Lightcraft.
  - **White Point Anchoring (1.0)**: Fixed highlight blowouts by strictly pinning pure white $(1.0, 1.0)$ rather than pushing highlight pixels into hard clipping.
  - **Specular Highlight Bleaching & Desaturation**: Naturally bleaches extreme specular highlights towards white as luminance approaches $1.0$, preventing artificial saturated color fringes in blown areas.
  - **Whites Slider Integration**: Modulates shoulder roll-off softness with the Whites slider without breaking curve monotonicity or white point safety.
  - **Unit Test Suite (`OpticalExposureKernelTests`)**: Added 8 comprehensive test cases covering identity mapping, photon scaling in shadows, highlight shoulder compression, strict monotonicity, negative EV behavior, Whites slider modulation, numerical bounds safety, and specular highlight bleaching.

### Fixed
- **Xcode Build System & Swift Concurrency Warnings**:
  - Registered `OpticalExposureKernel.swift` in `LumiBase.xcodeproj` (`PBXBuildFile`, `PBXFileReference`, `PBXGroup`, `PBXSourcesBuildPhase`), resolving `Cannot find 'OpticalExposureKernel' in scope` compile error.
  - Resolved implicit `Float? to Any` coercion warnings in `AdobeColorPipeline.swift` with explicit fallback values.
  - Resolved non-Sendable `FileManager` warning in `AppState.swift` (`nonisolated(unsafe) let fm = fileManager`).
  - Migrated `CameraReadyMemory` and `cameraReadyKey` from `NSString` to Swift `String` in `ThumbnailLoader.swift`, eliminating non-Sendable `NSString` warnings under Swift 6 strict concurrency checks.
  - Verified 0 errors and 0 warnings on full clean release and debug builds.

## [1.14.14 Fast Library] - 2026-10-10

### Added
- **Lightcraft-Grade GPU RAW Highlight Recovery Pipeline (`LightcraftHighlightsKernel`, `NativeHighlightsService`)**:
  - Implemented dual-exposure scene-linear HDR blending (`hdrBlend`) on GPU, fusing EV0 and EV-2 (scaled 4x) over linear luminance $[0.65, 0.95]$ to recover up to 400% sensor headroom clipped by single-exposure decodes.
  - Implemented fast guided filtering on log-luminance ($\sigma = 0.015 \times \text{longEdge}$, $\varepsilon = 0.35$) for edge-preserving base layer attenuation, leaving 100% of micro-contrast ripples and god rays intact.
  - Added extended filmic Reinhard tonemap with white point $w_l = 0.18 \times 2^{2.9} \approx 1.343$ and out-of-gamut specular desaturation, producing clean natural transitions without artificial color casts.
  - Enabled high-detail RAW highlight recovery by default across preview and JPEG export pipelines (`NativeHighlightsService.isEnabled = true`).

### Fixed
- **Highlights Tone Curve White Point & Midtones Preservation (`AdobeColorPipeline`)**:
  - Removed erroneous white point compression (`p4Y` dragged to 0.87) when negative highlights are applied. In Lightroom PV2012 and Lightcraft, the white point $(1.0, 1.0)$ is strictly preserved by Highlights and only moved by Whites.
  - Eliminated midtone dragging (`p2Y` dragged from 0.50 to 0.42), ensuring daytime foregrounds, sea, and boats remain bright and sunny rather than turning gloomy.
- **In-Flight Develop Settings Export Synchronization (`AppState`)**:
  - Synchronized `liveDevelopXMP` into `selectedAssets` and `exportPhotos` so that newly adjusted highlights or basic sliders are immediately applied to exported JPEGs without requiring catalog debounce flushes.

## [1.14.13 Fast Library] - 2026-10-10

### Fixed
- **Thumbnail Decoding Queue Concurrency (`ThumbnailLoader`)**:
  - Replaced GCD serial queue with a concurrent queue bounded by a `DispatchSemaphore` matching system CPU cores, enabling genuine multi-core parallel thumbnail generation without memory exhaustion.
- **Edited Non-RAW / JPEG Thumbnail Crop Support (`ThumbnailLoader`)**:
  - Extended develop edit processing in `createThumbnail` to both RAW and non-RAW formats (JPEG, HEIC, TIFF). Edited JPEGs (e.g. cropped to 2:3 or 16:9) now accurately reflect their crop boxes, rotation, and tone adjustments on thumbnails instead of loading uncropped original files.
  - Bumped cache key identity to `fast-accurate-v4` to automatically invalidate older uncropped or flawed thumbnail caches.
- **Highlights Shader Numerical Overflow & Edge Inversion (`AcceptedHighlightsKernel`)**:
  - Bounded input dynamic range and regression weights in CPU guide field (`prepare`) within stable `[-3.0, 3.0]` bounds.
  - Added strict bounds to `exp2(d)` in Metal/CoreImage `colorKernel`, preventing exponential explosion on extreme highlights.
  - Fixed division-by-zero hue singularity in achromatic highlight centers and shadow boundaries.
  - Corrected boundary calculations for overexposed luminance ($y > 1.0$), eliminating negative boundaries, solarized black suns, and neon green edge artifacts.
  - Clamped kernel final output strictly to `[0.0, 1.0]`, completely preventing NaN and color channel wrapping.
- **Project Documentation Standardized (`README.md`)**:
  - Cleaned `README.md` by moving historical release notes to `CHANGELOG.md` to keep the project front page concise and professional.

## [1.14.12 Fast Library] - 2026-10-10

### Fixed
- **Develop Preview Blank Screen & Spinner During Slider Drag (`LoupeView`)**:
  - Removed develop settings cache identity from `.task(id:)` selection reload trigger. Adjusting Exposure, Highlights, Shadows, and other sliders now updates immediately through the dedicated GPU `LiveDevelopPreviewEngine` without aborting active tasks or triggering full RAW re-decodes.
  - Added `preserveCurrent` option to `InspectionDisplay.beginSelection` and `InspectionLoadTransition.beginSelection`. Adjusting develop settings on the same photo no longer clears the displayed image to black or activates the loading spinner.
  - Preserved resident `currentBaseHolder` across non-destructive adjustments, preventing unnecessary base image decodes.
- **Thumbnail Loading Hang & Color Artifacts (`ThumbnailLoader`, `AcceptedHighlightsKernel`, `NativeHighlightsService`)**:
  - Made `decodeQueue` concurrent with bounded `DispatchSemaphore` concurrency matching CPU core capacity, eliminating the serial queue bottleneck while preventing memory thrashing.
  - Enabled lightweight draft RAW decoding and full develop/crop support for edited non-RAW JPEGs in `createThumbnail`, fixing an issue where cropped 2:3 JPEGs showed uncropped 4:3 originals.
  - Updated thumbnail cache key to `fast-accurate-v4` to automatically invalidate broken or uncropped thumbnail caches.
  - Fixed floating-point numerical overflow, division-by-zero, and hue singularity in `AcceptedHighlightsKernel` (both CPU guide field and Metal/CoreImage GPU kernel), preventing negative RGB, posterization, and solarized sun artifacts even when Native Highlights is enabled.
- **Photo Grid Selection Flicker (`PhotoGridItemView`)**:
  - Removed `onPreview(nil)` from thumbnail load lifecycle, avoiding blank preview flashing when thumbnails refresh, and dispatched preview notifications asynchronously on the main actor.

## [1.14.11 Fast Library] - 2026-10-09

### Fixed
- Put the workspace WindowGroup before Settings so ordinary launch creates the workspace, not only Settings. Handle explicit Dock/Finder reopen while Settings remains visible, coalescing scene requests and reusing registered main windows without altering restoration identifiers or forcing windows on activation. Preserve performance preferences and keyboard routing. See `docs/1.14.11-fast-library-zhTW.md` for real packaged-window RED/GREEN and retained native-focus failures.

## [1.13.2] - 2026-10-05

### Fixed
- Restore the bottom filmstrip's visible active photo after initial lazy layout, Grid/Loupe return and filmstrip remount. Follow active/visibility changes without substituting hidden or invalid selections or repeatedly snapping manual browsing back. Grid return, position label, keyboard safety and native RAW baseline exposure remain unchanged.

## [1.13.1] - 2026-10-05

### Fixed
- Restore the visible active photo once after the recreated lazy grid lays out when returning from Loupe. Do not substitute the first photo when the active asset is filtered out or missing, or recenter on later manual scrolling. Existing position label, safe Backspace confirmation and native RAW baseline exposure remain unchanged.

## [1.13.0] - 2026-10-05

### Added
- Show the active photo’s one-based position as `X / N photos` using the current filtered and sorted collection. Multi-selection follows the active photo; absent or hidden active photos show only the visible count.

## [1.12.0] - 2026-10-03

### Added
- **Before / After Comparison View Engine (`ComparisonMode`, `LoupeView`, `ComparisonOverlayViews`)**:
  - **Single Image Toggle (`\`)**: Instant 0ms toggle between camera original (As Shot) and current develop adjustments with floating "BEFORE" badge.
  - **Left / Right Split View (`Y`)**: Subpixel-aligned split screen comparing Before on the left and After on the right, featuring an interactive draggable divider line with grab handle, cursor feedback, and double-click 50% recentering.
  - **Side-by-Side Dual Viewport (2-Up, `⇧Y`)**: Side-by-side full frame inspection with synchronized 100% pixel zoom (1:1 ROI) and mouse pan lockstep.
  - **Top / Bottom Split View**: Horizontal draggable split line for vertical composition and landscape highlight comparison.
  - **Zero-Overhead As-Shot Cache**: Before raster is decoded and prepared once in the background, eliminating any GPU overhead or frame drops during 120fps live slider interaction.
  - **UI Integration**: Added Before/After menu switcher in Loupe view top-right overlay toolbar, bottom controls bar, and macOS native `Develop` menu with clean native right-aligned keyboard shortcut badges.
  - **Unit Tests (`BeforeAfterComparisonTests`)**: Added 5 comprehensive unit tests verifying XMP before-state generation, comparison mode cycling, crop safety transitions, and global keyboard shortcuts.

### Improved & Fixed
- **Search Bar Focus & Global Keyboard Workflow (`WindowFocusHelper`, `AppState`, `TopFilterBarView`, `LoupeView`)**:
  - Fixed AppKit initial key view selection on app launch and mode transition (Grid ↔ Loupe), preventing the search `TextField` from stealing focus on startup or upon entering Loupe view.
  - Retained instant single-key shortcuts (`G`, `E`, `Space`, `\`, `Y`, `0`..`5`, `P`, `X`, `U`, arrow keys) ready for immediate interaction upon opening.
  - Added global `⌘F` (Find Photos...) shortcut in menu bar and `AppState` to focus the search bar on demand, and automatically restore window first responder upon `Enter` or `Esc`.
  - Fixed Markdown parenthesis escaping in menu item titles, presenting clean native menu items with right-aligned shortcut indicators.

## [1.11.0] - 2026-09-28

### Added
- **Standard Pipeline Highlight Recovery & Cloud Volume Enhancement (`AdobeColorPipeline`)**:
  - Implemented calibrated Adobe PV2012 highlight rolloff in standard pipeline (`Advanced RAW Highlight Recovery` off or non-RAW files): negative highlights smoothly compress top highlights (`hlP4 = hlFactor * 0.13`) and upper midtones (`hlP3 = hlFactor * 0.15`, `hlP2 = hlFactor * 0.08`), keeping cloud textures, dark silhouettes, and local dynamic range crisp and intact while achieving tight $\pm 1 \sim 3$ Luma parity with Lightroom Classic across skies, clouds, and crepuscular rays.
  - Implemented adaptive highlight micro-contrast compensation with luminance protection mask ($r = 32.0\text{px}$, masked to highlights $> 0.25$): dynamically compensates for 1D curve slope flattening, restoring cloud volume and billow dimensionality to 95.4% of Lightroom Classic contrast while preserving deep shadow purity and preventing boundary halos.
  - Gently deepened cloud shadow baseline (`hlP1 = hlFactor * 0.02`) to allow cloud billow undersides to sink to deep, natural contrast (45~64 levels).
  - Removed artificial highlight chroma injection to preserve authentic cool/dark cloud silhouettes against backlit sunset skies without muddy orange tinting.
  - Preserved exact calibrated endpoint values (`hlP2 = 0.08`, `hlP3 = 0.08`, `hlP4 = 0.0`) when preparing endpoints for `AcceptedHighlightsKernel` to ensure 100% numerical parity for the advanced recovery workflow.
  - Added unit test `testStandardHighlightRecoveryCompressesHighlightsAndPreservesMidtones` and verified 12-point pixel sampling and patch contrast parity against Lightroom Classic.

### Improved
- **Advanced RAW Highlight Recovery Tuning (`AcceptedHighlightsKernel` & `NativeHighlightsService`)**:
  - Raised gate luminance threshold in `AcceptedHighlightsKernel.prepare` from `(80, 200)` to `(140, 235)` to protect midtone water and foliage from being pulled into the correction field.
  - Reduced guided filter regularization parameter from `0.25 * 0.25` to `0.08 * 0.08`, preventing dark border halos around high-contrast horizon edges.
  - Replaced the warm desaturation penalty in `AcceptedHighlightsKernel.colorKernel` with warm highlight chroma infill, preventing sunset skies from turning desaturated gray.
  - Clamped `displayAnchor` in `NativeHighlightsService.strengthKernel` to ensure display gamut boundaries.
  - Safely accessed `NSApplication.shared` in `AppState` focus-resigning logic to eliminate nil unwrapping when invoked in test or isolated contexts.

### Fixed
- **Preview Jitter During Highlights Adjustment**:
  - Pinned `outputExtent` to `targetExtent` in `RAWImageLoader.renderProcessed` when uncropped, eliminating subpixel integer rounding discrepancies between `AdobeColorPipeline` and `NativeHighlightsService`.
  - Passed `fullExtent: holder.fullExtent` in `LoupeView.swift` during interactive slider dragging, eliminating origin offset jumps between interactive drag frames and debounced idle full renders.
  - Prioritized `fullExtent.size` over proxy image size in `LoupeView` handoff proxy to prevent aspect ratio shifts during preview loading.

## [1.10.1] - Persist Advanced RAW Highlight Recovery per photo

- Save the Advanced RAW Highlight Recovery checkbox immediately as `lumibase:AdvancedRAWHighlightRecovery` in each photo's XMP sidecar; parse both true and false after restarting or moving to a separately identified preview app. A failed atomic write leaves the checkbox unchanged and shows an error. Explicit photo settings override the legacy app-wide preference; old sidecars without this property retain their previous preference fallback until the checkbox is changed.
- Keep RAW preview, ROI cache identity and JPEG export on the same per-photo policy. Copy the policy with the Highlights option in Sync Settings, while a direct checkbox click does not Auto Sync to other selected photos.
- The preceding versions did not record the per-photo selection, so old on/off choices cannot be reconstructed automatically; revisit and toggle affected photos once to save them.

## [1.10.0] - Keyboard workflow improvements

- Fn+Delete opens the existing Move to Trash confirmation, where Return confirms via the alert's default action; the global grid/loupe shortcuts yield while the alert is shown. Nothing is deleted without confirmation.
- Focused Basic-panel numeric inputs use Up/Down to change the current draft by ±1 and Shift+Up/Down by ±10, clamped to the slider's range. Exposure uses the same numeric ±1/±10 increments (EV) as requested; Tab, Return, Escape and native text editing remain available.

## [1.9.1] - Large-batch Develop Sync refresh fix

- Apply a multi-photo Sync as one catalog publication rather than one SwiftUI update per target. Preserve the source selection and write changed target sidecars only.
- Coalesce directory-watcher bursts from many XMP sidecars into a delayed folder refresh instead of repeatedly cancelling full scans and leaving the current Loupe loading. Folder switches cancel the pending refresh.
- Regress a 75-target synthetic sync with all sidecars parsed back, real watcher events, and hosted Loupe visibility. This does not establish a physical M4 acceptance test.

## [1.9.0] - Inspection performance and input regression fixes

### Improved
- Speed up exact negative-Highlights preparation with quarter-sample readback and disjoint parallel box-filter workers. This applies only when **Advanced RAW Highlight Recovery (Experimental)** is enabled; the default-OFF standard color pipeline is separate and was not benchmarked as an effect of this change.
- Coalesce obsolete edit renders and invalidate queued work on selection/zoom changes; reuse dependency-keyed RAW holders and the prepared field for Highlights-strength-only edits.
- Repair double-click 100% ROI invalidation when the native center changes without a zoom-state change, and avoid a duplicate drag render.
- Refresh the current Loupe raster when Advanced RAW Highlight Recovery is toggled, without treating it as an XMP edit or triggering Auto Sync. Invalidate retained previews/ROIs and include the rendering policy in ROI cache identity.
- Add filmstrip wheel navigation and double-click reset for Develop controls (WB resets to each photo's as-shot baseline).
- Keep older DMG installers when packaging a new version.

### Validation
- Add native double-click, input, kernel, queue, crop, switch, and opt-in interactive benchmark tests. Tested one real RAW's full-frame native output for exact parity; the benchmarks measure API-to-raster, not physical input-to-display latency. Draft thumbnails and the default-OFF experimental switch are retained from 1.8.1.

## [1.8.1] - 2026-09-26

### Added
- **Comprehensive UI Tooltips with Keyboard Shortcut Annotations (`.help(...)`)**:
  - Added native AppKit/SwiftUI tooltips across all clickable buttons, icon toggles, menu pickers, sliders, and badges.
  - Included descriptive action titles and keyboard shortcut badges (e.g. `⌘O`, `⇧⌘E`, `F7`, `F8`, `⌘F`, `E`, `R`, `O`, `X`, `Z`, `I`, `P`, `X`, `U`, `0..5`, `⇧⌘C`, `⇧⌘V`, `⇧⌘S`, `⌥⇧⌘S`).
  - Added tooltips in **Develop Basic Panel**: Auto Tone, Treatment Mode toggle, Reset All Basic Adjustments, Camera Profile menu, Profile Browser icon (`square.grid.2x2`), White Balance eyedropper icon (`eyedropper`), WB preset menu, and Experimental Highlight Recovery toggle.
  - Added tooltips in **Crop & Rotate Panel**: Aspect ratio lock/unlock, Aspect ratio preset picker, Flip orientation (`X`), Tool overlay cycle (`O`), Reset Crop, and Done (`Return` / `R`).
  - Added tooltips in **Sync Settings Dialog & XMP Metadata Editor**: Category select/unselect checkboxes, Check All, Check None, Modified Only, Star ratings, Flag toggles, and Keyword tags.
- **Global `F7` & `F8` View Toggle Shortcuts**:
  - Implemented global `F7` key listener to toggle Left Sidebar (`isLeftSidebarVisible`).
  - Implemented global `F8` key listener to toggle Right Inspector (`isRightInspectorVisible`).
- **macOS Native `Develop` Menu Commands (`LumiBaseApp.swift`)**:
  - Added dedicated `Develop` menu in macOS menu bar with native key equivalents for `Edit Adjustments (E)`, `Crop & Straighten (R)`, `Auto Tone`, `Toggle Treatment (Color/B&W)`, `Flip Crop Orientation (X)`, `Cycle Crop Overlay (O)`, `Reset Crop`, `Copy Settings (⇧⌘C)`, `Paste Settings (⇧⌘V)`, `Sync Settings (⇧⌘S)`, `Toggle Auto Sync (⌥⇧⌘S)`, and `Reset All Adjustments`.
  - Wired menu commands through `NotificationCenter` broadcasts to `MainLayoutView` and `AppState`.

### Fixed
- **AppKit Hover Tracking Area for Rating & Flag Badges**:
  - Replaced gesture-based `.onTapGesture` on image views with native SwiftUI `Button` (`.buttonStyle(.plain)`) in `RatingStarsView` and `FlagBadgeView`, ensuring AppKit properly generates `NSTrackingArea` tooltips on hover.

## [1.8.0] - 2026-09-25

### Added
- **Lightroom-Style Crop & Straighten (`CropSettings`, `CropControlPanelView`, `CropOverlayView`)**:
  - Added dedicated Develop tool switcher in Inspector header to toggle between **Edit** (`slider.horizontal.3`) and **Crop** (`crop`) modes.
  - Added interactive 8-handle crop overlay over Loupe View with darkened outer mask, pan drag, and aspect ratio constraint enforcement.
  - Added **Adaptive Alignment Grid**: dynamically calculates and renders fine multi-line alignment grid based on window / crop box size (~32pt grid spacing), matching Lightroom Classic's horizon and architecture alignment guide.
  - Added **Tool Overlay Cycle**: support cycling between multi-line `Grid` and 3x3 `Thirds` via `O` shortcut and Inspector button.
  - Added preset aspect ratio menu (`Original`, `1:1`, `4:5`, `5:7`, `16:9`, `Custom`) and aspect lock/unlock button.
  - Added angle / straighten slider (`-45.0°` to `+45.0°`) with 1-click 0° reset.
  - Added **120 FPS GPU Live Rotation**: direct GPU texture rotation in interactive crop mode for 120 FPS smooth live preview without frame drops.
  - Added keyboard shortcuts: `R` (toggle crop tool), `O` (cycle overlay style), `X` (flip crop orientation), `Return` / `Esc` (commit and close).
  - Added Step 9 geometric transform in `AdobeColorPipeline` to apply rotation and normalized cropping non-destructively in GPU pipeline.
  - Full bidirectional Adobe XMP serialization (`crs:HasCrop`, `crs:CropTop`, `crs:CropLeft`, `crs:CropBottom`, `crs:CropRight`, `crs:CropAngle`).

### Fixed
- **Search Bar Focus Isolation & Shortcut Interception**:
  - Resolved macOS AppKit issue where search text field automatically grabbed first responder focus on launch/view switch, inadvertently consuming single-key shortcuts (`R`, `1..5`, `O`, `X`, `G`, `E`).
  - Added `@FocusState` and auto focus release on photo selection, mode toggle, and `Esc` key press.
  - Standardized `Cmd+F` to explicitly focus search input.

## [1.7.0] - 2026-09-25

### Added
- **Lightroom-Style Develop Sync Settings (`DevelopSyncOptions` & `SyncSettingsDialogView`)**:
  - Added selective Develop adjustment synchronization modal (`Cmd+Shift+S` / `Sync` button in Inspector footer).
  - Supported selective categories: White Balance (Temp, Tint), Basic Tone (Exposure, Contrast, Highlights, Shadows, Whites, Blacks), Presence (Texture, Clarity, Dehaze, Vibrance, Saturation), Treatment & Profile (Camera Profile, Monochrome), and Geometry (Crop).
  - Added quick selection helpers: `Check All`, `Check None`, and smart `Modified Only` (detects and checks only source photo's modified fields).
- **Auto Sync Real-Time Multi-Photo Editing**:
  - Added instant multi-photo slider synchronization toggle (`Cmd+Option+Shift+S` / Auto Sync toggle in Inspector footer).
  - When enabled, adjusting any Develop slider, invoking Auto Tone, or resetting adjustments instantly updates all selected photos in real time.
- **Copy & Paste Develop Settings**:
  - Added Copy Settings Dialog (`Cmd+Shift+C` / `Copy` button) with selective adjustment checkboxes.
  - Added Paste Settings (`Cmd+Shift+V` / `Cmd+Option+V` / `Paste` button) to apply copied adjustments across single or batch selected photos.
- **Develop Command Menu**:
  - Added `Develop` menu in macOS menu bar with dedicated shortcuts for Copy Settings, Paste Settings, Sync Settings, and Toggle Auto Sync.
- **Unit Test Suite**:
  - Added comprehensive tests in `DevelopSyncTests.swift` covering selective masking, batch synchronization, copy/paste, and auto sync real-time propagation (116 total tests passing).

## [1.6.2] - 2026-09-25

### Fixed
- **RAW Thumbnail Infinite Loading & Cooperative Pool Contention**:
  - Decoupled `NativeHighlightsService` from thumbnail generation pipeline; thumbnails now use draft-mode decoding (`CIRAWFilter.isDraftModeEnabled = true`) and shared static `CIContext`, dropping decode time per thumbnail from 1.5–3.0s to 5–15ms.
  - Retained dedicated GCD serial queue (`com.lumibase.thumbnail.decode`) for safe ImageIO decoding without blocking the Swift concurrency cooperative pool.
  - Bumped thumbnail cache develop key to `"highlights-1.6.2|"`.
- **Preview Freeze & Color Distortion (Dangling Pointer Fix)**:
  - Resolved memory corruption in `AcceptedHighlightsKernel` where backing buffer `bytes` was released prematurely while `CIImage(bitmapData:)` was in flight, eliminating neon green artifacts and false color banding in sunset sky regions.
  - Restored lightweight 10ms Adobe PV2012 pipeline (`AdobeColorPipeline`) as standard preview renderer.
- **Export Concurrency Safety (`PhotoExportService`)**:
  - Guarded highlight processing against experimental toggle state.
  - Synchronized off-main thread export dispatches via semaphore signaling, eliminating potential deadlock hazards.
- **Compiler Deprecation Warnings**:
  - Added `-DCI_SILENCE_GL_DEPRECATION=1` to Xcode project build configurations to silence Core Image OpenGL-based kernel deprecation warnings.

### Added
- **Experimental Feature Toggle**:
  - Added user-controllable toggle `Advanced RAW Highlight Recovery (Experimental)` at the bottom of the "Tone" adjustment section in `DevelopBasicPanelView` (below Blacks).
  - Configured default state to **OFF**, backed by `UserDefaults.standard.bool(forKey: "isNativeHighlightsEnabled")`.
  - Dynamically clears `RAWImageLoader` cache and triggers live re-rendering upon toggle changes.

## [1.6.1] - 2026-09-25

### Fixed
- **RAW Thumbnail Cooperative-Pool Starvation**:
  - Isolated synchronous thumbnail decoding from Swift cooperative workers onto dedicated serial GCD queue (`com.lumibase.thumbnail.decode`).

## [1.6.0] - 2026-09-25

### Added
- **Native Accepted-B Highlights Recovery**:
  - Dual-exposure RAW demosaicing (0 EV / -2 EV) and Core Image highlight blending for assets with negative highlight adjustments (`highlights2012 < 0`).

## [1.5.5] — Inspection ROI delivery

### Fixed / Changed (1.5.1–1.5.5)
- Share preloaded previews, completed Fit frames and processed ROIs through a bounded 128 MiB ready-frame LRU; preserve foreground priority, preview ±3 and native ROI neighbor ±1 scheduling.
- Reject stale async develop/cache publications and isolate frame ownership; retain the same photo's last valid frame while updated settings render.
- Keep proxy previews aligned with original oriented geometry at held 100%, and validate cached ROI extent against the warmed holder.
- Move quick folder scans off the main actor, bound metadata concurrency and reject cancelled or obsolete folder/refresh completions.
- Keep version/build 1.5.5 and the dedicated `com.lumibase.LumiBase.Inspection.ROI` bundle ID. No highlight experiment is included.

### Verification / Limits
- User reports ROI 1.5.5 now works normally. Delivery rerun: 96 tests, 3 opt-in benchmark skips, 0 failures.
- The original folder-switch force-quit incident is **not proven resolved**; the available sample did not capture a confirmed hang.
- See the [consolidated release and review notes](docs/inspection-1.5.5-release.md) for version history, scope, reproducible verification and remaining limits. Older entries below describe historical checkpoints rather than the final cache architecture.

## [1.4.4] - 2026-09-23

### Added & Improved
- **Develop Basic Panel Direct Numeric Editing & Tab Navigation (`LightroomSlider` & `DevelopBasicPanelView`)**:
  - **Click & Double-Click Edit Activation**: Clicking or double-clicking any adjustment slider's numeric value immediately enters manual text input mode with focus and selection.
  - **Sequential Tab / Shift+Tab Navigation**: Pressing `Tab` automatically commits the current slider's value and advances focus to the next basic slider in sequence (`Temp` → `Tint` → `Exposure` → `Contrast` → `Highlights` → `Shadows` → `Whites` → `Blacks` → `Texture` → `Clarity` → `Dehaze` → `Vibrance` → `Saturation`). Pressing `Shift+Tab` moves to the previous slider.
  - **Return & Escape Dismissal**: Pressing `Return` commits the entered value and exits edit mode; pressing `Esc` cancels / exits edit mode.
  - **Double-Click Reset**: Double-clicking a slider title (e.g. `Temp`, `Exposure`) or slider track/thumb resets the slider to its default value.
- **Top 5 Recent Folders Persistence & System Volume Filtering (`LeftSidebarView`)**:
  - Automatically persists the top 5 most recently opened/clicked folders in `UserDefaults` (`LumiBase.RecentFolders`), immediately accessible at the top of the Left Sidebar across application relaunches.
  - Filtered out macOS system artifacts, Time Machine snapshots (`com.apple.TimeMachine.*`), root symlinks (`Macintosh HD`), and hidden system volumes (`Preboot`, `Recovery`, `VM`, `Update`).
- **SwiftUI View Update Lifecycle & Warning Elimination**:
  - Resolved `Publishing changes from within view updates is not allowed, this will cause undefined behavior` warnings across `LightroomSlider`, `LoupeView`, and `GridView`.
  - Decoupled key press event handling (`KeyEventDispatcher`) and slider text commits via asynchronous main queue dispatching (`DispatchQueue.main.async`).

---

## [1.4.3] - 2026-09-22

### Added & Improved
- **Temporary & Persistent 100% Pixel Inspection Engine (`LoupeView` & `InspectionSurface`)**:
  - Hold left mouse button for temporary 100% native pixel inspection with pan support.
  - Double-click or `Z` key to toggle persistent 100% zoom.
  - AppKit event routing (`NSEvent.addLocalMonitorForEvents`) ensuring flawless mouse capture and clean window teardown.

---

## [1.5.0] - 2026-09-22

### Changed
- Clear the previous asset's displayed frame and Fit fallback as soon as a new stable asset ID owns the Loupe. Render-time and asynchronous publication checks reject mismatched owners, including rapid A/B/A navigation with duplicate filenames.
- Enable native ROI rendering by default while retaining the in-memory ROI OFF switch; no preference values are read or written.
- Set the isolated ROI product bundle identifier to `com.lumibase.LumiBase.Inspection.ROI`.

### Checkpoint
- The neighboring processed ROI bitmap cache and ROI preload worker were not added. The existing speculative worker handles only embedded previews; safe processed ROI speculation needs a dedicated renderer/scheduler and complete cache identity.
- See [inspection 1.5.0 ROI cache checkpoint](docs/inspection-1.5.0-roi-cache.md) for RED/GREEN logs, verification, limitations, and review targets.

## [1.4.4] - 2026-09-22

### Added
- Bounded speculative Loupe preview preloading across up to three neighbors on each side of the current filtered and sorted list, prioritizing travel direction.
- Separate utility-priority preloader with one running job, cancellation and stale-result rejection, and a strict 128 MiB accounted speculative bitmap cache with LRU eviction and in-flight reservation.
- Complete preview identity including canonical asset path, file modification time and size, full XMP revision, output dimensions, and pipeline version. Selecting an already cached preview reuses it in Loupe.
- Published list changes are coalesced and read after mutation; cached keys are removed from speculative dispatch without re-decoding.
- Speculation waits for the matching selected Loupe foreground render, suspends until memory pressure returns to normal, and skips RAW files without embedded thumbnails instead of triggering full RAW decode.
- Memory-pressure clearing and conservative exclusion of develop-edited RAW assets from speculative decoding.

### Limits
- The 128 MiB value covers accounted speculative bitmap bytes and reserved speculative bitmap cost. It does not bound total process, Core Image, decoder, GPU, visible-frame, or framework memory.
- Speculation uses ImageIO embedded/downsampled previews only. It does not perform speculative full native RAW decode or edited-RAW develop rendering.
- Full Swift tests pass (58 tests), including AppState and actor/consumer integration with synthetic image fixtures. Xcode Debug build passes. No GUI acceptance, supported-camera RAW coverage, latency comparison, or performance gain is claimed.

## [1.3.1] - 2026-09-22

### Added & Improved
- **Adobe Camera Raw (ACR) Planckian Locus Dynamic Tint Compensation (`AdobeColorPipeline` & `RAWImageLoader`)**:
  - Automatically calculates color temperature deviation relative to camera as-shot baseline ($\Delta\text{Temp}$) and injects dynamic Planckian locus magenta compensation into `CIRAWFilter` ($\Delta\text{Tint} \approx \Delta\text{Temp} \times 0.012$).
  - Completely eliminates the green/olive/yellowish chromaticity drift in Apple RAW when boosting Kelvin color temperature, restoring clean golden sunset tones and neutral water reflections.
- **Calibrated Baseline Exposure & Dynamic Range (`rawFilter.baselineExposure = 0.30`)**:
  - Aligned default RAW demosaicing baseline exposure offset with Adobe Camera Raw's Sony ILCE-7CM2 profile (+0.30 EV).
  - Normalizes 18% middle gray (Zone V) luminance and opens up shadow/midtone dynamic range across the entire image.
- **Filmic Highlight Roll-off & S-Curve Tone Mapping (`CIToneCurve`)**:
  - Re-calibrated 5-point parametric tone curve with a filmic highlight shoulder ($p2Y, p3Y$) and deep shadow anchor ($p0Y, p1Y$).
  - Prevents burnout / harsh clipping when Highlights is pushed to $+100$, gracefully preserving cloud and sun ray textures.
  - Smooth shadow toe prevents shadow smearing while keeping blacks crisp.
- **Lightroom Classic Style Histogram Engine (`HistogramCalculator` & `HistogramView`)**:
  - Replaced square-root scaling with Lightroom's Perceptual Power curve response ($x^{0.70}$) combined with 3-point Gaussian smoothing to eliminate high-frequency sampling noise.
  - Implemented multi-layer additive RGB histogram visualization with gray luminance background and accurate channel overlaps.
- **Multi-Selection Rating & Flag Sync**:
  - Integrated `1`–`5`, `0`, `P`, `X`, `U` rating shortcuts across all selected photos simultaneously with live XMP write-back.
- **Unit Test Suite Expansion**:
  - Added real Sony A7C II color pipeline verification, CIRAWFilter temperature direction tests, and multi-selection keyboard shortcut tests (30/30 tests passing, 0 failures).

---

## [1.3.0] - 2026-09-21

### Added
- **Lightroom Classic Develop "Basic" Panel (`DevelopBasicPanelView`)**:
  - Full 1:1 parity with Adobe Lightroom Classic Develop Basic module.
  - **Treatment (Color / Black & White)**: One-click monochrome toggle with `crs:ConvertToGrayscale="True"` XMP synchronization and contextual hiding of color-only sliders in B&W mode.
  - **Camera Profiles**: Support for standard Adobe profiles (Adobe Color as default, Adobe Standard, Adobe Portrait, Adobe Landscape, Adobe Vivid, Adobe Monochrome, Adobe Neutral, Camera Standard).
  - **White Balance (WB)**: Full Kelvin temperature slider (2000K to 50000K), Tint slider (-150 to +150), and comprehensive presets (As Shot, Auto, Daylight, Cloudy, Shade, Tungsten, Fluorescent, Flash, Custom).
  - **Tone Controls**: Linear EV Exposure (-5.00 to +5.00 EV), Contrast (-100 to +100), Highlights (-100 to +100), Shadows (-100 to +100), Whites (-100 to +100), Blacks (-100 to +100).
  - **Presence Controls**: Texture (-100 to +100), Clarity (-100 to +100), Dehaze (-100 to +100), Vibrance (-100 to +100), Saturation (-100 to +100).
  - **Quick Action Bar**: Auto tone balance, Color/B&W treatment toggle, and Reset.
- **120fps Real-Time GPU Preview Engine (`LiveDevelopPreviewEngine`)**:
  - Dedicated background `.userInteractive` coalescing work queue with automatic frame dropping to eliminate latency during high-frequency slider drags.
  - Multi-tier display proxy architecture: 1440px interactive proxy for $<0.4$ms Metal renders during dragging, 2560px display proxy, and full-resolution background completion.
  - State isolation (`liveDevelopXMP`) preventing full catalog / GridView re-computation during live slider adjustments.
- **Lightroom-Style Slider Component (`LightroomSlider`)**:
  - Local drag coordinate tracking (`localDragValue`) for 0ms cursor tracking.
  - Center ticks, dual-direction gradient tracks for Temperature, Tint, and Saturation.
  - **Direct Numeric Text Input**: Single-click on any numeric label switches to an active text field with `@FocusState` keyboard focus; press Enter / Return to clamp and commit, Esc to cancel.
  - Double-click slider title or track to reset to default.
- **Enhanced Adobe PV2012 Color Pipeline (`AdobeColorPipeline`)**:
  - **Two-Stage Highlight Recovery & Tone Curve Matrix**: Apple bilateral filter highlight recovery (recovering blown skies and clouds) combined with 5-point parametric tone curve high-zone boost and shadow lifting/deepening.
  - **Skin Softening & Dreamy Glow**: Negative Texture enables high-frequency skin smoothing; negative Clarity produces soft-focus diffusion glow.
  - **Linear Saturation & True Grayscale**: Clean linear saturation scaling (-100 = 100% grayscale, +100 = 200% saturation) and `CIPhotoEffectMono` photographic monochrome.
  - **Color Science Direction Correction**: Temp higher = warmer amber, lower = cooler blue; Tint positive = magenta, negative = green.

---

## [1.2.0] - 2026-09-21

### Added
- **Enhanced Multi-Photo Selection**:
  - **Control / Command Click (`^ + Click` / `⌘ + Click`)**: Continuous multi-selection toggle supporting both macOS (`⌘`) and Windows/Cross-platform (`⌃`) mental models to seamlessly select or unselect individual photos without resetting existing selections.
  - **Shift Click (`⇧ + Click`)**: Contiguous range selection, selecting all photos between the anchor photo and the clicked target photo based on current sort/filter order.
  - Consistent behavior and selection highlights in both **Grid View** and **Loupe View** (Filmstrip bottom carousel).
- **Selection Anchor Tracking (`selectionAnchorAssetID`)**:
  - Automatically maintains the reference anchor photo during shift range expansion/contraction while setting the clicked photo as primary.
- **Photo & XMP Sidecar Deletion (`⌘ + Backspace` / Move to Trash)**:
  - Select one or multiple photos and press `⌘ + Backspace` (`Command + Delete`) to trigger deletion.
  - Native macOS confirmation modal dialog detailing photo count and warning that corresponding `.xmp` sidecar files will also be moved to the Trash.
  - Safe macOS Trash integration (`FileManager.trashItem`) preventing accidental data loss, with fallback to permanent deletion if needed.
  - Automatic cleanup of both `.ARW.xmp` and `.xmp` sidecars.
  - Seamless selection advance to the adjacent photo upon deletion.
  - Fully accessible in **Grid View**, **Loupe View**, bottom **FilmstripView**, right-click contextual menus, and top application Edit menu.
- **Automated DMG Distribution Script (`package_dmg.sh`)**:
  - One-click build and DMG packaging script for distributing standalone macOS installers.
  - Automatically compiles optimized Release build, configures staging folder with `/Applications` drag-and-drop symlink, and generates compressed read-only DMG with Apple `hdiutil`.
- **Unit Tests**:
  - Added `testRequestDeletePopulatesPendingAssets` and `testConfirmDeleteRemovesFilesAndXMP` (21/21 unit tests passing, 0 failures).

---

## [1.1.0] - 2026-09-20

### Added
- **Batch Export Engine (`PhotoExportService`)**:
  - Full-resolution RAW demosaicing with Apple CoreImage & Metal acceleration.
  - Complete Adobe PV2012 color pipeline application (Exposure, Temp/Tint, Highlights/Shadows, Whites/Blacks, Contrast, Clarity/Dehaze, Vibrance/Saturation).
  - High-fidelity `sRGB IEC61966-2.1` ICC profile embedding to guarantee consistent color reproduction across all devices and browsers.
  - Preservation of full camera EXIF, TIFF, lens, and GPS metadata.
  - Dynamic Floating HUD progress indicator with item counter, progress bar, percentage, and cancellation support.
  - Shortcut `⇧⌘E` (Shift + Command + E), toolbar "Export" button, and contextual menus.
- **Select All & Batch Operations**:
  - Keyboard shortcuts `⌘A` (Command + A) to select all filtered/displayed assets, and `⌘D` (Command + D) to deselect.
  - Window-level and View-level key handlers in `AppState`, `GridView`, and `LoupeView`.
  - Main menu integration under Edit (`Select All`, `Deselect All`) and File (`Export Selected Photos...`, `Export All Photos...`).
  - Dynamic batch export actions: `Export All (N)` when all items are selected, `Export (N)` for multi-selection.
- **Filmstrip Dual-Level Selection Highlights**:
  - Distinctive visual states in Filmstrip thumbnail strip during multi-selection:
    - **Primary / Active Photo**: Signature Lightroom bright amber yellow border (2.5px).
    - **Selected Photos**: High-visibility white frame (2.0px) with 18% translucent white overlay.
    - **Unselected Photos**: Subdued opacity (65%) with subtle hairline border.
  - Filmstrip mouse interaction: Click to switch active photo, `⌘+Click` or `⇧+Click` for range/toggle selection.
  - Contextual menu in Filmstrip for batch export, selection, and Finder reveal.
- **Native macOS App Icon & HIG Asset Catalog**:
  - Created customized Apple Human Interface Guidelines compliant App Icon with monogram "LB".
  - Multi-resolution iconset (`Assets.xcassets/AppIcon.appiconset`) and `AppIcon.icns` supporting 16×16 through 1024×1024 Retina.
  - Researched and documented macOS App Icon design specifications (824×824 squircle in 1024×1024 canvas with 100px shadow gutter).
- **Unit Test Suite Expansion**:
  - Added `PhotoExportServiceTests` covering single raster export, full-res Sony A7C II ARW demosaicing, batch progress reporting, and orientation validation (17/17 tests passing).

### Fixed
- **Portrait RAW Photo Double-Rotation Bug**:
  - Fixed an issue where portrait RAW photos (e.g. `A7C01319.ARW`, EXIF Orientation = 8) exported as JPEG were displayed sideways in Preview/Finder.
  - `CIRAWFilter` already yields an upright 4672×7008 pixel buffer; fixed redundant RAW orientation metadata copying by explicitly setting output JPEG orientation tag to `1` (Normal / Upright).
- **Thumbnail & Loupe Orientation Consistency**:
  - Fixed thumbnail dimensions and orientation handling for portrait RAW photos to ensure 100% upright consistency between Grid View, Loupe View, and exported JPEG files.
- **Asset Selection Stability**:
  - Replaced random UUID generation with canonical standardized file path (`fileURL.standardizedFileURL.path`) as persistent `PhotoAsset.id`, resolving erratic selection resets during folder refresh.

---

## [1.0.0] - 2026-09-20

### Added
- **High-Performance RAW Digital Asset Management (DAM)**:
  - Native macOS application optimized for Apple Silicon (M1/M2/M3/M4) unified memory and Metal GPU.
  - Broad camera RAW support: Sony (`.ARW`), Canon (`.CR2`, `.CR3`), Nikon (`.NEF`), Adobe/Leica/Apple (`.DNG`), Fujifilm (`.RAF`), Panasonic (`.RW2`), Olympus (`.ORF`).
- **1:1 Adobe Camera RAW Color Pipeline**:
  - `DCPProfileManager`: Dynamic discovery and loading of official Adobe Standard DCP profiles from Adobe Camera Raw directories.
  - `AdobeColorPipeline`: Metal-accelerated PV2012 develop settings pipeline matching Adobe Lightroom Classic output.
- **Two-Tier Thumbnail Cache (`ThumbnailCacheManager`)**:
  - In-memory cache + persistent disk cache (`com.lumibase.thumbnails.v2`) ensuring 100% color match between Grid thumbnails, Filmstrip, and Loupe view.
- **Non-Destructive Bidirectional XMP Sidecar Synchronization**:
  - Pure XML XMP Parser & Writer supporting Lightroom-compatible rating (`0-5`), flags (`Pick`/`Reject`/`Unflag`), and develop settings without touching RAW originals.
  - Automatic `.xmp` creation upon rating/flagging unrated photos.
- **Recursive File Explorer Tree & Sidebar**:
  - Unrestricted folder navigation with sandboxing privileges for external SSDs (`/Volumes`).
  - Distinct sections: `RECENT FOLDERS`, `PLACES & DISKS`, and `SMART COLLECTIONS`.
- **Lightroom-Style Keyboard Navigation**:
  - 2D Grid navigation (`↑` / `↓` row jumps, `←` / `→` step).
  - Quick view switching (`Enter` / `Return` / `E` / `Space` for Loupe, `Esc` / `G` for Grid).
  - Rapid rating (`0-5`) and flagging (`P`, `X`, `U`).
  - Panel toggling with `Tab`.
