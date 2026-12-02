import Foundation
import CoreImage
import CoreVideo
import ImageIO
import CoreGraphics

/// Native DNG color pipeline (route A): reads a demosaiced LinearRaw DNG raster,
/// applies the Adobe DCP for the camera (white balance via AsShotNeutral, ForwardMatrix
/// color conversion with DNG-SDK white anchoring, HueSatMap in ProPhoto space,
/// LookTable in linear sRGB, BaselineExposure), and returns a linear-sRGB CIImage
/// that feeds the existing PV2012 develop stage in place of the CIRAWFilter base.
///
/// Semantics mirror the offline reference implementation validated against
/// Lightroom exports (see docs/dng-dcp-pipeline-plan-zh-TW.md). Any mismatch
/// (Bayer DNG, unsupported compression, missing DCP) returns nil so the caller
/// falls back to CIRAWFilter.
public enum DNGDCPColorService {

    public struct BaseResult {
        public let image: CIImage
        /// Scene white temperature (Kelvin) derived from AsShotNeutral via the DCP
        /// color matrices (DNG SDK neutralToXy iteration).
        public let temperature: Float
    }

    public static func makeBaseImage(url: URL) -> BaseResult? {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return nil }
        guard let tiff = TIFFReader(data: data) else { return nil }
        guard let meta = DNGMetadata(tiff: tiff) else { return nil }
        guard let profile = DCPProfileManager.shared.profile(for: meta.cameraModel, requestedProfile: "Adobe Standard"),
              profile.forwardMatrix1 != nil || profile.colorMatrix1 != nil else { return nil }
        guard let raster = decodeLinearRaster(tiff: tiff, meta: meta) else { return nil }
        return renderBase(raster: raster, meta: meta, profile: profile)
    }

    /// Adobe white-balance calibration for a CIRAWFilter-rendered DNG.
    /// CIRAWFilter derives its neutral from the DNG's embedded color
    /// matrices (and ignores neutralTemperature/neutralTint on LinearRaw
    /// DNGs); for DxO exports those matrices are DxO's own and the render
    /// lands ~200K warmer than ACR (DSC02147 test frame: CIRAW 4242K vs
    /// ACR 4450K). ACR instead interprets AsShotNeutral through the
    /// camera's Adobe Standard DCP matrices (this computation: 4458K;
    /// DSC01982: 5787K vs ACR 5800K). Returns that interpretation
    /// (temperature, tint) plus a 3x3 correction (row-major) that
    /// AdobeColorPipeline applies at process entry to re-neutralize the
    /// CIRAW render: a von Kries scaling in XYZ between the
    /// embedded-matrix white and the DCP-matrix white, folded into the
    /// sRGB working space. Tint is the white point's signed distance from
    /// the Planckian locus scaled to Adobe tint units (~x2000; the two
    /// reference frames with known Lightroom tints +25/+26 compute to
    /// +25/+29). Nil when no Adobe Standard profile or no embedded
    /// matrices are available.
    public static func adobeWBCalibration(url: URL, cirawTemperature: Float) -> (temperature: Float, tint: Float, correction: [Float])? {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let tiff = TIFFReader(data: data),
              let meta = DNGMetadata(tiff: tiff),
              let profile = DCPProfileManager.shared.profile(for: meta.cameraModel, requestedProfile: "Adobe Standard"),
              let pcm1 = profile.colorMatrix1 ?? profile.forwardMatrix1,
              let pcm2 = profile.colorMatrix2 ?? profile.colorMatrix1 ?? profile.forwardMatrix1,
              let ecm1 = meta.colorMatrix1,
              let ecm2 = meta.colorMatrix2 ?? meta.colorMatrix1 else { return nil }
        let asn = meta.asShotNeutral
        let pt1 = DCPStage.illuminantTemperature(profile.calibrationIlluminant1)
        let pt2 = DCPStage.illuminantTemperature(profile.calibrationIlluminant2 ?? 21)
        let et1 = DCPStage.illuminantTemperature(meta.calibrationIlluminant1 ?? 17)
        let et2 = DCPStage.illuminantTemperature(meta.calibrationIlluminant2 ?? 21)
        guard let a = neutralXY(cm1: pcm1, cm2: pcm2, t1: pt1, t2: pt2, asn: asn),
              let e = neutralXY(cm1: ecm1, cm2: ecm2, t1: et1, t2: et2, asn: asn) else { return nil }
        let xyA = a.xy
        // CIRAW's effective white: its own stated temperature (which the
        // embedded-matrix iteration does NOT always reproduce — DSC01982:
        // embedded 5340K vs CIRAW 5787K) with the embedded white's locus
        // distance. Rebuild its chromaticity from those two facts.
        guard let xyC = whiteXY(temperature: Double(cirawTemperature), duv: e.duv) else { return nil }
        let temp = a.temp
        // Tint: signed locus distance of the Adobe white (see header note).
        let denom = 1.5 - xyA.0 + 6 * xyA.1
        let u = 2 * xyA.0 / denom, v = 3 * xyA.1 / denom
        let mired = 1e6 / temp
        let table = DCPStage.ruv
        var locus = (table[table.count - 1].1, table[table.count - 1].2)
        for i in 1..<table.count where mired <= table[i].0 {
            let f = (mired - table[i - 1].0) / (table[i].0 - table[i - 1].0)
            locus = (table[i - 1].1 + f * (table[i].1 - table[i - 1].1),
                     table[i - 1].2 + f * (table[i].2 - table[i - 1].2))
            break
        }
        let du = u - locus.0, dv = 2 * (v - locus.1)
        let duv = (v >= locus.1 ? 1.0 : -1.0) * (du * du + dv * dv).squareRoot()
        let tint = Float(max(-50, min(50, duv * 2000)))
        // Von Kries in XYZ between the two whites, folded to sRGB. Only the
        // diagonal is applied, scaled 0.6: the full matrix's channel mixing
        // overshot in the app's working space on the DSC02147 test frame,
        // and the diagonal at full strength overshot blue ~1.6x; 0.6 landed
        // the neutral patch within ~2 counts of the Lightroom render.
        func xyz(_ xy: (Double, Double)) -> [Double] { [xy.0 / xy.1, 1, (1 - xy.0 - xy.1) / xy.1] }
        let ax = xyz(xyA), cx = xyz(xyC)
        let ratio = [ax[0] / cx[0], ax[1] / cx[1], ax[2] / cx[2]]
        let xyzToSRGB: [Double] = [3.2406, -1.5372, -0.4986, -0.9689, 1.8758, 0.0415, 0.0557, -0.2040, 1.0570]
        let sRGBToXYZ: [Double] = [0.4124, 0.3576, 0.1805, 0.2126, 0.7152, 0.0722, 0.0193, 0.1192, 0.9505]
        var corr = [Float](repeating: 0, count: 9)
        for r in 0..<3 {
            var diag = 0.0
            for k in 0..<3 { diag += xyzToSRGB[r * 3 + k] * ratio[k] * sRGBToXYZ[k * 3 + r] }
            corr[r * 3 + r] = Float(1 + 0.6 * (diag - 1))
        }
        return (Float(temp), tint, corr)
    }

    /// Scene-white chromaticity of a neutral under a pair of color matrices:
    /// iterate xy -> temperature -> matrix mix -> XYZ of neutral -> xy,
    /// exactly as DCPStage does for its pipeline matrix. Also returns the
    /// white's temperature and its true signed locus distance (Duv, CIE
    /// 1960 uv).
    private static func neutralXY(cm1: [Double], cm2: [Double], t1: Double, t2: Double, asn: [Double]) -> (xy: (Double, Double), temp: Double, duv: Double)? {
        var xy = (0.3457, 0.3585)
        for _ in 0..<30 {
            let temp = DCPStage.xyToTemperature(x: xy.0, y: xy.1)
            let mix = DCPStage.mixFactor(temp: temp, t1: t1, t2: t2)
            let cm = DCPStage.mix(cm1, cm2, mix)
            guard let inv = DCPStage.invert(cm) else { return nil }
            let xyz = DCPStage.mulVec(inv, asn)
            let sum = xyz[0] + xyz[1] + xyz[2]
            if sum <= 0 { return nil }
            let nxy = (xyz[0] / sum, xyz[1] / sum)
            if abs(nxy.0 - xy.0) + abs(nxy.1 - xy.1) < 1e-7 { xy = nxy; break }
            xy = nxy
        }
        let temp = DCPStage.xyToTemperature(x: xy.0, y: xy.1)
        let (u, v) = uvOf(xy)
        let (lu, lv, _) = locusUV(mired: 1e6 / temp)
        let duv = (v >= lv ? 1.0 : -1.0) * ((u - lu) * (u - lu) + (v - lv) * (v - lv)).squareRoot()
        return (xy, temp, duv)
    }

    /// CIE 1960 uv of an xy chromaticity, in the Robertson table's convention.
    private static func uvOf(_ xy: (Double, Double)) -> (Double, Double) {
        let denom = 1.5 - xy.0 + 6 * xy.1
        return (2 * xy.0 / denom, 3 * xy.1 / denom)
    }

    /// Planckian locus point (u, v) and isotemperature slope at a mired
    /// value, interpolated from the Robertson table.
    private static func locusUV(mired: Double) -> (Double, Double, Double) {
        let table = DCPStage.ruv
        for i in 1..<table.count where mired <= table[i].0 {
            let f = (mired - table[i - 1].0) / (table[i].0 - table[i - 1].0)
            return (table[i - 1].1 + f * (table[i].1 - table[i - 1].1),
                    table[i - 1].2 + f * (table[i].2 - table[i - 1].2),
                    table[i - 1].3 + f * (table[i].3 - table[i - 1].3))
        }
        let last = table[table.count - 1]
        return (last.1, last.2, last.3)
    }

    /// Chromaticity of the white at a temperature with a signed locus
    /// distance: the locus point displaced along its isotemperature line.
    private static func whiteXY(temperature: Double, duv: Double) -> (Double, Double)? {
        guard temperature > 0 else { return nil }
        let (lu, lv, slope) = locusUV(mired: 1e6 / temperature)
        let len = (1 + slope * slope).squareRoot()
        // Isotemperature direction with a positive v component (the side
        // positive Duv lives on): -(1, slope) normalized, slopes being < 0.
        let u = lu - duv * (1 / len), v = lv - duv * (slope / len)
        let d = 1.5 / (1 + u / 2 - 2 * v)
        return (u * d / 2, v * d / 3)
    }

    /// Shadow-compensation strength (0...1) for a LinearRaw DNG that will be
    /// rendered through CIRAWFilter instead of this service. CIRAWFilter's
    /// linear-DNG path crushes shadows relative to the same camera's Bayer
    /// rendering (no equivalent of the Bayer path's black-level / gain-map
    /// interpretation). The strength follows the file's own BaselineExposure:
    /// DxO exports carrying +0.35 (e.g. Sony A7R V) already render at matching
    /// levels through CIRAWFilter and need no compensation; files at 0
    /// (e.g. DJI Mini 3 Pro) need full compensation. Returns 0 for files that
    /// are not LinearRaw DNGs. Fitted 2026-11-30 on the Big Bend reference set.
    public static func linearDNGShadowCompensation(url: URL) -> Double {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let tiff = TIFFReader(data: data),
              let meta = DNGMetadata(tiff: tiff) else { return 0 }
        return min(max((0.35 - meta.baselineExposure) / 0.35, 0), 1)
    }

    // MARK: - Linear raster decode

    private static func decodeLinearRaster(tiff: TIFFReader, meta: DNGMetadata) -> [Float]? {
        let width = meta.width, height = meta.height
        var raster = [Float](repeating: 0, count: width * height * 3)
        let lut = meta.linearizationTable
        let black = Float(meta.blackLevel)
        let white = Float(meta.whiteLevel)

        func store(_ v: UInt16) -> Float {
            if let lut {
                let idx = min(Int(v), lut.count - 1)
                return Float(lut[idx]) / 65535.0
            }
            let denom = max(white - black, 1)
            return (Float(v) - black) / denom
        }

        if let tiles = meta.tiles {
            let tilesAcross = (width + tiles.tileWidth - 1) / tiles.tileWidth
            let ok = raster.withUnsafeMutableBufferPointer { buf -> Bool in
                let base = buf.baseAddress!
                var allOK = true
                let lock = NSLock()
                DispatchQueue.concurrentPerform(iterations: tiles.offsets.count) { ti in
                    guard let tileData = tiff.dataSlice(offset: tiles.offsets[ti], count: tiles.byteCounts[ti]),
                          let px = decodeTile(tileData, compression: meta.compression, tiff: tiff,
                                              expectedWidth: tiles.tileWidth, expectedHeight: tiles.tileLength) else {
                        lock.lock(); allOK = false; lock.unlock(); return
                    }
                    let tx = (ti % tilesAcross) * tiles.tileWidth
                    let ty = (ti / tilesAcross) * tiles.tileLength
                    let tw = px.width, th = px.height
                    for row in 0..<th {
                        let gy = ty + row
                        if gy >= height { break }
                        for col in 0..<tw {
                            let gx = tx + col
                            if gx >= width { break }
                            let src = (row * tw + col) * 3
                            let dst = (gy * width + gx) * 3
                            base[dst] = store(px.samples[src])
                            base[dst + 1] = store(px.samples[src + 1])
                            base[dst + 2] = store(px.samples[src + 2])
                        }
                    }
                }
                return allOK
            }
            return ok ? raster : nil
        }

        if let strips = meta.strips {
            var y = 0
            for si in strips.offsets.indices {
                guard let stripData = tiff.dataSlice(offset: strips.offsets[si], count: strips.byteCounts[si]),
                      let px = decodeTile(stripData, compression: meta.compression, tiff: tiff,
                                          expectedWidth: width, expectedHeight: height) else { return nil }
                let rows = min(px.height, height - y)
                for row in 0..<rows {
                    for col in 0..<width {
                        let src = (row * px.width + col) * 3
                        let dst = ((y + row) * width + col) * 3
                        raster[dst] = store(px.samples[src])
                        raster[dst + 1] = store(px.samples[src + 1])
                        raster[dst + 2] = store(px.samples[src + 2])
                    }
                }
                y += px.height
            }
            return raster
        }
        return nil
    }

    private struct TilePixels { let width: Int; let height: Int; let samples: [UInt16] }

    /// Decodes one tile/strip into interleaved UInt16 RGB samples (stored values, no color conversion).
    private static func decodeTile(_ data: Data, compression: Int, tiff: TIFFReader,
                                   expectedWidth: Int, expectedHeight: Int) -> TilePixels? {
        switch compression {
        case 1: // uncompressed
            let count = data.count / 2
            guard count >= 3, expectedWidth > 0, count % (expectedWidth * 3) == 0 else { return nil }
            var samples = [UInt16](repeating: 0, count: count)
            samples.withUnsafeMutableBufferPointer { buf in
                data.withUnsafeBytes { raw in
                    let src = raw.bindMemory(to: UInt8.self)
                    for i in 0..<count {
                        let b0 = UInt16(src[i * 2]), b1 = UInt16(src[i * 2 + 1])
                        buf[i] = tiff.littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1)
                    }
                }
            }
            return TilePixels(width: expectedWidth, height: count / (expectedWidth * 3), samples: samples)
        case 52546: // JPEG XL
            // The type hint is required: ImageIO does not sniff raw JXL codestreams.
            let srcOpts: [CFString: Any] = [kCGImageSourceTypeIdentifierHint: "public.jpeg-xl"]
            guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts as CFDictionary),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let w = cg.width, h = cg.height
            guard cg.bitsPerComponent == 16 else { return nil }
            // CoreGraphics has no 3-component 16-bit integer context; draw into an
            // RGBA 16-bit context (alpha ignored) and deinterleave.
            let bytesPerRow = w * 4 * 2
            var buffer = [UInt16](repeating: 0, count: w * h * 4)
            let ok = buffer.withUnsafeMutableBufferPointer { buf -> Bool in
                guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                          bitsPerComponent: 16, bytesPerRow: bytesPerRow,
                                          space: cg.colorSpace ?? CGColorSpace(name: CGColorSpace.linearSRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue) else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            // The bitmap-context buffer is already top-first (verified visually:
            // flipping here produced tile-row bands with upside-down content).
            // Deinterleave RGBA -> RGB.
            var out = [UInt16](repeating: 0, count: w * h * 3)
            buffer.withUnsafeBufferPointer { bb in
                out.withUnsafeMutableBufferPointer { ob in
                    for row in 0..<h {
                        let src = bb.baseAddress!.advanced(by: row * w * 4)
                        let dst = ob.baseAddress!.advanced(by: row * w * 3)
                        for col in 0..<w {
                            dst[col * 3] = src[col * 4]
                            dst[col * 3 + 1] = src[col * 4 + 1]
                            dst[col * 3 + 2] = src[col * 4 + 2]
                        }
                    }
                }
            }
            return TilePixels(width: w, height: h, samples: out)
        default:
            return nil
        }
    }

    // MARK: - DCP color stage

    private static func renderBase(raster: [Float], meta: DNGMetadata, profile: DCPProfile) -> BaseResult? {
        let width = meta.width, height = meta.height
        let asn = meta.asShotNeutral
        guard asn.count == 3, asn[1] > 0 else { return nil }

        let stage = DCPStage(profile: profile, asShotNeutral: asn)
        let exposureScale = Float(pow(2.0, meta.baselineExposure))
        let invASN = [Float(1.0 / asn[0]), Float(1.0 / asn[1]), Float(1.0 / asn[2])]

        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                  kCVPixelFormatType_64RGBAHalf,
                                  attrs as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer else { return nil }
        if let linearSRGB = CGColorSpace(name: CGColorSpace.linearSRGB) {
            CVBufferSetAttachment(pixelBuffer, kCVImageBufferCGColorSpaceKey, linearSRGB, .shouldPropagate)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let dst = base.assumingMemoryBound(to: Float16.self)

        let m = stage.cameraToXYZ // camera (WB-normalized) -> XYZ D50
        let xyzToPP = DCPStage.xyzToProPhoto
        let ppToXYZ = DCPStage.proPhotoToXYZ
        let xyzToSRGB = DCPStage.xyzD50ToSRGB
        let hueSat = stage.hueSatTable // interpolated, flat triples, or nil
        let hueSatDims = stage.hueSatDims
        let look = stage.lookTable
        let lookDims = stage.lookDims
        let toneCurve = stage.toneCurve

        DispatchQueue.concurrentPerform(iterations: height) { row in
            let rowBase = row * width * 3
            let dstRow = row * (rowBytes / MemoryLayout<Float16>.size)
            for col in 0..<width {
                let i = rowBase + col * 3
                var r = raster[i] * invASN[0] * exposureScale
                var g = raster[i + 1] * invASN[1] * exposureScale
                var b = raster[i + 2] * invASN[2] * exposureScale

                // camera -> XYZ D50
                var x = m[0] * r + m[1] * g + m[2] * b
                var y = m[3] * r + m[4] * g + m[5] * b
                var z = m[6] * r + m[7] * g + m[8] * b

                // XYZ -> ProPhoto, HueSatMap, back to XYZ
                var pr = xyzToPP[0] * x + xyzToPP[1] * y + xyzToPP[2] * z
                var pg = xyzToPP[3] * x + xyzToPP[4] * y + xyzToPP[5] * z
                var pb = xyzToPP[6] * x + xyzToPP[7] * y + xyzToPP[8] * z
                if let hueSat, let hueSatDims {
                    (pr, pg, pb) = applyTable(r: pr, g: pg, b: pb, table: hueSat, dims: hueSatDims)
                    x = ppToXYZ[0] * pr + ppToXYZ[1] * pg + ppToXYZ[2] * pb
                    y = ppToXYZ[3] * pr + ppToXYZ[4] * pg + ppToXYZ[5] * pb
                    z = ppToXYZ[6] * pr + ppToXYZ[7] * pg + ppToXYZ[8] * pb
                }

                // XYZ -> linear sRGB, LookTable
                r = xyzToSRGB[0] * x + xyzToSRGB[1] * y + xyzToSRGB[2] * z
                g = xyzToSRGB[3] * x + xyzToSRGB[4] * y + xyzToSRGB[5] * z
                b = xyzToSRGB[6] * x + xyzToSRGB[7] * y + xyzToSRGB[8] * z
                if let look, let lookDims {
                    (r, g, b) = applyTable(r: r, g: g, b: b, table: look, dims: lookDims)
                }

                // ACR default rendering curve: applied in gamma space (as in the
                // validated reference), then converted back to linear so the app
                // develop stage works on a base with ACR's default tone shape.
                // Without this the DCP base is strictly linear and renders far
                // darker/flatter than both ACR and the old CIRAWFilter base
                // (which had Apple's boost curve baked in).
                r = Self.applyDefaultToneCurve(r, curve: toneCurve)
                g = Self.applyDefaultToneCurve(g, curve: toneCurve)
                b = Self.applyDefaultToneCurve(b, curve: toneCurve)

                let o = dstRow + col * 4
                dst[o] = Float16(r)
                dst[o + 1] = Float16(g)
                dst[o + 2] = Float16(b)
                dst[o + 3] = 1.0
            }
        }

        let image = CIImage(cvPixelBuffer: pixelBuffer)
        return BaseResult(image: image, temperature: Float(stage.temperature))
    }

    private static func applyDefaultToneCurve(_ linear: Float, curve: PchipCurve) -> Float {
        let x = max(linear, 0)
        let enc = x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1.0 / 2.4) - 0.055
        let y = max(curve.evaluate(Double(enc)), 0)
        let dec = y <= 0.04045 ? y / 12.92 : pow((y + 0.055) / 1.055, 2.4)
        return Float(dec)
    }

    /// HSV table application (HueSatMap / LookTable), trilinear with hue wrap.
    /// Table layout: [hue][sat][val] triples of (dhue degrees, dsat scale, dval scale).
    private static func applyTable(r: Float, g: Float, b: Float, table: [Float], dims: [Int]) -> (Float, Float, Float) {
        let (h, s, v) = rgb2hsv(r: max(r, 0), g: max(g, 0), b: max(b, 0))
        let hd = dims[0], sd = dims[1], vd = dims[2]
        let hf = h / 360.0 * Float(hd)
        let sf = min(max(s, 0), 1) * Float(sd - 1)
        let vf = vd > 1 ? min(max(v, 0), 1) * Float(vd - 1) : 0
        let h0 = ((Int(floor(hf)) % hd) + hd) % hd
        let h1 = (h0 + 1) % hd
        let fh = hf - floor(hf)
        let s0 = Int(floor(sf)); let s1 = min(s0 + 1, sd - 1); let fs = sf - Float(s0)
        let v0 = Int(floor(vf)); let v1 = min(v0 + 1, vd - 1); let fv = vf - Float(v0)
        func e(_ hi: Int, _ si: Int, _ vi: Int, _ c: Int) -> Float {
            table[((hi * sd + si) * vd + vi) * 3 + c]
        }
        var d = (Float(0), Float(0), Float(0))
        for c in 0..<3 {
            let lo = (e(h0, s0, v0, c) * (1 - fh) + e(h1, s0, v0, c) * fh) * (1 - fs)
                   + (e(h0, s1, v0, c) * (1 - fh) + e(h1, s1, v0, c) * fh) * fs
            let hi = (e(h0, s0, v1, c) * (1 - fh) + e(h1, s0, v1, c) * fh) * (1 - fs)
                   + (e(h0, s1, v1, c) * (1 - fh) + e(h1, s1, v1, c) * fh) * fs
            let val = lo * (1 - fv) + hi * fv
            if c == 0 { d.0 = val } else if c == 1 { d.1 = val } else { d.2 = val }
        }
        return hsv2rgb(h: h + d.0, s: min(max(s * d.1, 0), 1), v: max(v * d.2, 0))
    }

    private static func rgb2hsv(r: Float, g: Float, b: Float) -> (Float, Float, Float) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h: Float = 0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        let s = mx > 0 ? d / mx : 0
        return (h, s, mx)
    }

    private static func hsv2rgb(h: Float, s: Float, v: Float) -> (Float, Float, Float) {
        let hh = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let c = v * s
        let x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        var r: Float = 0, g: Float = 0, b: Float = 0
        switch hh {
        case 0..<1: (r, g, b) = (c, x, 0)
        case 1..<2: (r, g, b) = (x, c, 0)
        case 2..<3: (r, g, b) = (0, c, x)
        case 3..<4: (r, g, b) = (0, x, c)
        case 4..<5: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }
}

// MARK: - Monotone cubic (PCHIP) curve

/// Fritsch-Carlson monotone cubic interpolation, matching scipy's
/// PchipInterpolator used by the validated reference implementation.
/// Extrapolates linearly with the end slope outside the point range.
private struct PchipCurve {
    let xs: [Double], ys: [Double], ms: [Double] // node slopes

    init(points: [(x: Double, y: Double)]) {
        let pts = points.sorted { $0.x < $1.x }
        xs = pts.map(\.x); ys = pts.map(\.y)
        let n = pts.count
        var h = [Double](repeating: 0, count: max(n - 1, 0))
        var d = [Double](repeating: 0, count: max(n - 1, 0))
        for i in 0..<(n - 1) { h[i] = xs[i + 1] - xs[i]; d[i] = (ys[i + 1] - ys[i]) / h[i] }
        var m = [Double](repeating: 0, count: n)
        if n == 2 { m[0] = d[0]; m[1] = d[0] }
        if n > 2 {
            m[0] = d[0]; m[n - 1] = d[n - 2]
            for i in 1..<(n - 1) {
                if d[i - 1] * d[i] <= 0 { m[i] = 0 }
                else {
                    let w1 = 2 * h[i] + h[i - 1], w2 = h[i] + 2 * h[i - 1]
                    m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
                }
            }
        }
        ms = m
    }

    func evaluate(_ x: Double) -> Double {
        let n = xs.count
        guard n >= 2 else { return ys.first ?? x }
        if x <= xs[0] { return ys[0] + ms[0] * (x - xs[0]) }
        if x >= xs[n - 1] { return ys[n - 1] + ms[n - 1] * (x - xs[n - 1]) }
        var lo = 0, hi = n - 1
        while hi - lo > 1 { let mid = (lo + hi) / 2; if xs[mid] <= x { lo = mid } else { hi = mid } }
        let h = xs[lo + 1] - xs[lo]
        let t = (x - xs[lo]) / h
        let t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * ys[lo] + (t3 - 2 * t2 + t) * h * ms[lo]
             + (-2 * t3 + 3 * t2) * ys[lo + 1] + (t3 - t2) * h * ms[lo + 1]
    }
}

// MARK: - DCP stage precomputation (DNG SDK math, mirrors the validated reference)

private struct DCPStage {
    let cameraToXYZ: [Float] // 9, row-major
    let temperature: Double
    let hueSatTable: [Float]?
    let hueSatDims: [Int]?
    let lookTable: [Float]?
    let lookDims: [Int]?
    let toneCurve: PchipCurve

    static let xyzD50ToSRGB: [Float] = [
        3.1338561, -1.6168667, -0.4906146,
        -0.9787684, 1.9161415, 0.0334540,
        0.0719453, -0.2289981, 1.4052427
    ]
    static let xyzToProPhoto: [Float] = [
        1.3459433, -0.2556075, -0.0511118,
        -0.5445989, 1.5081673, 0.0205351,
        0.0, 0.0, 1.2118128
    ]
    // Exact inverse of xyzToProPhoto above (DNG SDK pair). Do NOT substitute the
    // published ROMM ProPhoto->XYZ matrix: it is not the inverse of this
    // XYZ->ProPhoto matrix (its [1][1] is 1.3039675 vs the true 0.7118741),
    // and mixing the two pairs scales the green axis ~1.83x.
    static let proPhotoToXYZ: [Float] = [
        0.7976749, 0.1351917, 0.0313534,
        0.2880403, 0.7118741, 0.0000857,
        0.0, 0.0, 0.8252100
    ]
    private static let xyzSRGBD50: [Double] = [
        0.4360657, 0.3851471, 0.1430664,
        0.2224885, 0.7168739, 0.0606079,
        0.0139160, 0.0970763, 0.7141733
    ]

    init(profile: DCPProfile, asShotNeutral asn: [Double]) {
        let t1 = Self.illuminantTemperature(profile.calibrationIlluminant1)
        let t2 = Self.illuminantTemperature(profile.calibrationIlluminant2 ?? 21)
        let cm1 = profile.colorMatrix1 ?? profile.forwardMatrix1!
        let cm2 = profile.colorMatrix2 ?? cm1
        let fm1 = profile.forwardMatrix1
        let fm2 = profile.forwardMatrix2 ?? fm1

        // neutralToXy: iterate xy -> temperature -> matrix mix -> XYZ of neutral -> xy
        var xy = (0.3457, 0.3585)
        var mix = 1.0
        for _ in 0..<30 {
            let temp = Self.xyToTemperature(x: xy.0, y: xy.1)
            mix = Self.mixFactor(temp: temp, t1: t1, t2: t2)
            let cm = Self.mix(cm1, cm2, mix)
            guard let inv = Self.invert(cm) else { break }
            let xyz = Self.mulVec(inv, asn)
            let sum = xyz[0] + xyz[1] + xyz[2]
            if sum <= 0 { break }
            let nxy = (xyz[0] / sum, xyz[1] / sum)
            if abs(nxy.0 - xy.0) + abs(nxy.1 - xy.1) < 1e-7 { xy = nxy; break }
            xy = nxy
        }
        let temp = Self.xyToTemperature(x: xy.0, y: xy.1)
        mix = Self.mixFactor(temp: temp, t1: t1, t2: t2)
        self.temperature = temp

        let cm = Self.mix(cm1, cm2, mix)
        var m: [Double]
        if let fm1 {
            let fm = Self.mix(fm1, fm2 ?? fm1, mix)
            let whiteXYZ = [xy.0 / xy.1, 1.0, (1 - xy.0 - xy.1) / xy.1]
            let cameraWhite = Self.mulVec(cm, whiteXYZ)
            // camXYZ (XYZ -> camera) = (FM * diag(1/cameraWhite))^-1
            var fwdScaled = fm
            for row in 0..<3 {
                for col in 0..<3 {
                    fwdScaled[row * 3 + col] = fm[row * 3 + col] / cameraWhite[col]
                }
            }
            if let camXYZ = Self.invert(fwdScaled) {
                // RT/DNG-SDK white anchoring through the D50 sRGB matrix roundtrip
                var camRGB = Self.mul(camXYZ, Self.xyzSRGBD50)
                for row in 0..<3 {
                    let s = camRGB[row * 3] + camRGB[row * 3 + 1] + camRGB[row * 3 + 2]
                    if abs(s) > 1e-12 {
                        camRGB[row * 3] /= s; camRGB[row * 3 + 1] /= s; camRGB[row * 3 + 2] /= s
                    }
                }
                if let invCamRGB = Self.invert(camRGB) {
                    m = Self.mul(Self.xyzSRGBD50, invCamRGB)
                } else {
                    m = Self.mul(Self.xyzSRGBD50, Self.invert(camXYZ) ?? fm)
                }
            } else {
                m = fm
            }
        } else {
            // ColorMatrix-only profile: invert CM, then Bradford-adapt scene white to D50
            let whiteXYZ = [xy.0 / xy.1, 1.0, (1 - xy.0 - xy.1) / xy.1]
            if let invCM = Self.invert(cm) {
                let adapt = Self.bradfordAdapt(from: whiteXYZ, to: [0.9642, 1.0, 0.8251])
                m = Self.mul(adapt, invCM)
            } else {
                m = cm
            }
        }
        self.cameraToXYZ = m.map(Float.init)

        // HueSatMap interpolated with the same illuminant mix (weight of map 1 = mix)
        if let dims = profile.hueSatMapDims, dims.count == 3,
           let d1 = profile.hueSatMapData1 {
            let count = dims[0] * dims[1] * dims[2] * 3
            if d1.count >= count {
                if let d2 = profile.hueSatMapData2, d2.count >= count {
                    var table = [Float](repeating: 0, count: count)
                    for i in 0..<count { table[i] = Float(Double(d1[i]) * mix + Double(d2[i]) * (1 - mix)) }
                    self.hueSatTable = table
                } else {
                    self.hueSatTable = Array(d1.prefix(count))
                }
                self.hueSatDims = dims
            } else {
                self.hueSatTable = nil; self.hueSatDims = nil
            }
        } else {
            self.hueSatTable = nil; self.hueSatDims = nil
        }

        if let dims = profile.lookTableDims, dims.count == 3,
           let data = profile.lookTableData, data.count >= dims[0] * dims[1] * dims[2] * 3 {
            self.lookTable = Array(data.prefix(dims[0] * dims[1] * dims[2] * 3))
            self.lookDims = dims
        } else {
            self.lookTable = nil; self.lookDims = nil
        }

        // Default rendering curve: the profile's own ProfileToneCurve when it
        // has one, otherwise ACR's default curve (Adobe Standard has none).
        if let tc = profile.toneCurve, tc.count >= 2 {
            self.toneCurve = PchipCurve(points: tc.map { (x: Double($0.x), y: Double($0.y)) })
        } else {
            self.toneCurve = PchipCurve(points: [(0.0, 0.0), (0.25, 0.175), (0.5, 0.525), (0.75, 0.85), (1.0, 1.0)])
        }
    }

    // MARK: matrix helpers (row-major 3x3, [Double])

    static func mul(_ a: [Double], _ b: [Double]) -> [Double] {
        var r = [Double](repeating: 0, count: 9)
        for i in 0..<3 { for j in 0..<3 { for k in 0..<3 { r[i * 3 + j] += a[i * 3 + k] * b[k * 3 + j] } } }
        return r
    }
    static func mulVec(_ a: [Double], _ v: [Double]) -> [Double] {
        [a[0] * v[0] + a[1] * v[1] + a[2] * v[2],
         a[3] * v[0] + a[4] * v[1] + a[5] * v[2],
         a[6] * v[0] + a[7] * v[1] + a[8] * v[2]]
    }
    static func invert(_ a: [Double]) -> [Double]? {
        let det = a[0] * (a[4] * a[8] - a[5] * a[7]) - a[1] * (a[3] * a[8] - a[5] * a[6]) + a[2] * (a[3] * a[7] - a[4] * a[6])
        guard abs(det) > 1e-14 else { return nil }
        let id = 1.0 / det
        return [
            (a[4] * a[8] - a[5] * a[7]) * id, (a[2] * a[7] - a[1] * a[8]) * id, (a[1] * a[5] - a[2] * a[4]) * id,
            (a[5] * a[6] - a[3] * a[8]) * id, (a[0] * a[8] - a[2] * a[6]) * id, (a[2] * a[3] - a[0] * a[5]) * id,
            (a[3] * a[7] - a[4] * a[6]) * id, (a[1] * a[6] - a[0] * a[7]) * id, (a[0] * a[4] - a[1] * a[3]) * id
        ]
    }
    static func mix(_ a: [Double], _ b: [Double], _ w1: Double) -> [Double] {
        (0..<9).map { a[$0] * w1 + b[$0] * (1 - w1) }
    }
    static func bradfordAdapt(from white: [Double], to target: [Double]) -> [Double] {
        let mb: [Double] = [0.8951, 0.2664, -0.1614, -0.7502, 1.7135, 0.0367, 0.0389, -0.0685, 1.0296]
        let w1 = mulVec(mb, white), w2 = mulVec(mb, target)
        var diag = [Double](repeating: 0, count: 9)
        for i in 0..<3 { diag[i * 3 + i] = w1[i] > 0 ? max(0.1, min(w2[i] / w1[i], 10)) : 1 }
        guard let invMB = invert(mb) else { return [1, 0, 0, 0, 1, 0, 0, 0, 1] }
        return mul(mul(invMB, diag), mb)
    }

    static func illuminantTemperature(_ id: Int) -> Double {
        switch id {
        case 17, 3: return 2850
        case 21, 19, 10: return 6500
        case 23: return 5000
        case 20, 1, 9, 4, 18: return 5500
        case 22, 11: return 7500
        case 24: return 3200
        default: return 6500
        }
    }
    static func mixFactor(temp: Double, t1: Double, t2: Double) -> Double {
        if temp <= min(t1, t2) { return t1 <= t2 ? 1 : 0 }
        if temp >= max(t1, t2) { return t1 <= t2 ? 0 : 1 }
        let f = (1 / temp - 1 / t2) / ((1 / t1) - (1 / t2))
        return min(1, max(0, f))
    }

    // Robertson xy -> temperature (DNG SDK table, via RawTherapee dcp.cc)
    static let ruv: [(Double, Double, Double, Double)] = [
        (0, 0.18006, 0.26352, -0.24341), (10, 0.18066, 0.26589, -0.25479), (20, 0.18133, 0.26846, -0.26876),
        (30, 0.18208, 0.27119, -0.28539), (40, 0.18293, 0.27407, -0.30470), (50, 0.18388, 0.27709, -0.32675),
        (60, 0.18494, 0.28021, -0.35156), (70, 0.18611, 0.28342, -0.37915), (80, 0.18740, 0.28668, -0.40955),
        (90, 0.18880, 0.28997, -0.44278), (100, 0.19032, 0.29326, -0.47888), (125, 0.19462, 0.30141, -0.58204),
        (150, 0.19962, 0.30921, -0.70471), (175, 0.20525, 0.31647, -0.84901), (200, 0.21142, 0.32312, -1.0182),
        (225, 0.21807, 0.32909, -1.2168), (250, 0.22511, 0.33439, -1.4512), (275, 0.23247, 0.33904, -1.7298),
        (300, 0.24010, 0.34308, -2.0637), (325, 0.24702, 0.34655, -2.4681), (350, 0.25591, 0.34951, -2.9641),
        (375, 0.26400, 0.35200, -3.5814), (400, 0.27218, 0.35407, -4.3633), (425, 0.28039, 0.35577, -5.3762),
        (450, 0.28863, 0.35714, -6.7262), (475, 0.29685, 0.35823, -8.5955), (500, 0.30505, 0.35907, -11.324),
        (525, 0.31320, 0.35968, -15.628), (550, 0.32129, 0.36011, -23.325), (575, 0.32931, 0.36038, -40.770),
        (600, 0.33724, 0.36051, -116.45)
    ]
    static func xyToTemperature(x: Double, y: Double) -> Double {
        let u = 2 * x / (1.5 - x + 6 * y)
        let v = 3 * y / (1.5 - x + 6 * y)
        var lastDT = 0.0
        for idx in 1...30 {
            var du = 1.0, dv = ruv[idx].3
            let len = (du * du + dv * dv).squareRoot()
            du /= len; dv /= len
            var dt = -(u - ruv[idx].1) * dv + (v - ruv[idx].2) * du
            if dt <= 0 || idx == 30 {
                if dt > 0 { dt = 0 }
                dt = -dt
                let f = idx == 1 ? 0.0 : dt / (lastDT + dt)
                return 1e6 / (ruv[idx - 1].0 * f + ruv[idx].0 * (1 - f))
            }
            lastDT = dt
        }
        return 6500
    }
}

// MARK: - DNG metadata

private struct DNGMetadata {
    let cameraModel: String
    let asShotNeutral: [Double]
    let colorMatrix1: [Double]?
    let colorMatrix2: [Double]?
    let calibrationIlluminant1: Int?
    let calibrationIlluminant2: Int?
    let baselineExposure: Double
    let width: Int
    let height: Int
    let compression: Int
    let linearizationTable: [UInt16]?
    let blackLevel: Double
    let whiteLevel: Double
    let tiles: (tileWidth: Int, tileLength: Int, offsets: [Int], byteCounts: [Int])?
    let strips: (offsets: [Int], byteCounts: [Int])?

    init?(tiff: TIFFReader) {
        // Collect all IFDs: IFD0 chain + SubIFDs of each
        var ifds: [TIFFReader.IFD] = []
        var next: Int? = tiff.firstIFDOffset
        var guardCount = 0
        while let off = next, guardCount < 16 {
            guardCount += 1
            guard let ifd = tiff.readIFD(at: off) else { break }
            ifds.append(ifd)
            if let subs = ifd.uint32s(tag: 0x014A) {
                for s in subs { if let sub = tiff.readIFD(at: Int(s)) { ifds.append(sub) } }
            }
            next = ifd.nextOffset
        }
        guard !ifds.isEmpty else { return nil }

        func firstEntry(_ tag: UInt16) -> TIFFReader.Entry? {
            for ifd in ifds { if let e = ifd.entries[tag] { return e } }
            return nil
        }

        // Main image IFD: LinearRaw (34892), 3 samples, largest area
        var mainIFD: TIFFReader.IFD?
        var bestArea = -1
        for ifd in ifds {
            guard ifd.uint16(tag: 0x0106) == 34892, ifd.uint16(tag: 0x0115) == 3,
                  let w = ifd.uint32(tag: 0x0100), let h = ifd.uint32(tag: 0x0101) else { continue }
            if Int(w) * Int(h) > bestArea { bestArea = Int(w) * Int(h); mainIFD = ifd }
        }
        guard let main = mainIFD,
              let w = main.uint32(tag: 0x0100), let h = main.uint32(tag: 0x0101) else { return nil }
        self.width = Int(w); self.height = Int(h)
        self.compression = Int(main.uint16(tag: 0x0103) ?? 1)

        guard let modelEntry = firstEntry(0xC614), let model = tiff.string(entry: modelEntry) else { return nil }
        self.cameraModel = model
        guard let asnEntry = firstEntry(0xC628) else { return nil }
        let asn = tiff.rationals(entry: asnEntry)
        guard asn.count >= 3 else { return nil }
        self.asShotNeutral = asn
        if let cm = firstEntry(0xC621) {
            let v = tiff.srationals(entry: cm)
            self.colorMatrix1 = v.count >= 9 ? v : nil
        } else { self.colorMatrix1 = nil }
        if let cm = firstEntry(0xC622) {
            let v = tiff.srationals(entry: cm)
            self.colorMatrix2 = v.count >= 9 ? v : nil
        } else { self.colorMatrix2 = nil }
        self.calibrationIlluminant1 = firstEntry(0xC65A).flatMap { tiff.uint16s(entry: $0).first }.map(Int.init)
        self.calibrationIlluminant2 = firstEntry(0xC65B).flatMap { tiff.uint16s(entry: $0).first }.map(Int.init)
        if let be = firstEntry(0xC62A) {
            self.baselineExposure = tiff.rationals(entry: be).first ?? 0
        } else { self.baselineExposure = 0 }

        if let lt = main.entries[0xC618] ?? firstEntry(0xC618) {
            let vals = tiff.uint16s(entry: lt)
            self.linearizationTable = vals.isEmpty ? nil : vals
        } else { self.linearizationTable = nil }

        if let bl = main.entries[0xC61A] ?? firstEntry(0xC61A) {
            let r = tiff.rationals(entry: bl)
            self.blackLevel = r.first ?? 0
        } else { self.blackLevel = 0 }
        if let wl = main.uint32(tag: 0xC61D) {
            self.whiteLevel = Double(wl)
        } else {
            let bits = Int(main.uint16(tag: 0x0102) ?? 16)
            self.whiteLevel = Double((1 << bits) - 1)
        }

        if let tw = main.uint32(tag: 0x0142), let tl = main.uint32(tag: 0x0143),
           let offs = main.uint32s(tag: 0x0144), let counts = main.uint32s(tag: 0x0145),
           offs.count == counts.count, !offs.isEmpty {
            self.tiles = (Int(tw), Int(tl), offs.map(Int.init), counts.map(Int.init))
            self.strips = nil
        } else if let offs = main.uint32s(tag: 0x0111), let counts = main.uint32s(tag: 0x0117),
                  offs.count == counts.count, !offs.isEmpty {
            self.tiles = nil
            self.strips = (offs.map(Int.init), counts.map(Int.init))
        } else {
            return nil
        }
    }
}

// MARK: - Minimal TIFF reader

private struct TIFFReader {
    let data: Data
    let littleEndian: Bool
    let firstIFDOffset: Int

    struct Entry { let type: UInt16; let count: Int; let valueOffset: Int; let entryOffset: Int }
    struct IFD {
        let entries: [UInt16: Entry]
        let nextOffset: Int?
        let reader: TIFFReader
        func uint16(tag: UInt16) -> UInt16? {
            guard let e = entries[tag] else { return nil }
            return reader.uint16s(entry: e).first
        }
        func uint32(tag: UInt16) -> UInt32? {
            guard let e = entries[tag] else { return nil }
            return reader.uint32s(entry: e)?.first
        }
        func uint32s(tag: UInt16) -> [UInt32]? { entries[tag].flatMap { reader.uint32s(entry: $0) } }
    }

    init?(data: Data) {
        guard data.count >= 8 else { return nil }
        self.data = data
        if data[0] == 0x49 && data[1] == 0x49 { self.littleEndian = true }
        else if data[0] == 0x4D && data[1] == 0x4D { self.littleEndian = false }
        else { return nil }
        let b = [data[4], data[5], data[6], data[7]]
        let off = littleEndian
            ? Int(b[0]) | (Int(b[1]) << 8) | (Int(b[2]) << 16) | (Int(b[3]) << 24)
            : (Int(b[0]) << 24) | (Int(b[1]) << 16) | (Int(b[2]) << 8) | Int(b[3])
        self.firstIFDOffset = off
        guard firstIFDOffset > 0 else { return nil }
    }

    func readUInt16(at offset: Int) -> UInt16? {
        guard offset + 2 <= data.count else { return nil }
        return data.withUnsafeBytes { raw -> UInt16 in
            let b = raw.bindMemory(to: UInt8.self)
            return littleEndian ? UInt16(b[offset]) | (UInt16(b[offset + 1]) << 8)
                                : (UInt16(b[offset]) << 8) | UInt16(b[offset + 1])
        }
    }
    func readUInt32(at offset: Int) -> UInt32? {
        guard offset + 4 <= data.count else { return nil }
        return data.withUnsafeBytes { raw -> UInt32 in
            let b = raw.bindMemory(to: UInt8.self)
            if littleEndian {
                return UInt32(b[offset]) | (UInt32(b[offset + 1]) << 8) | (UInt32(b[offset + 2]) << 16) | (UInt32(b[offset + 3]) << 24)
            }
            return (UInt32(b[offset]) << 24) | (UInt32(b[offset + 1]) << 16) | (UInt32(b[offset + 2]) << 8) | UInt32(b[offset + 3])
        }
    }

    func readIFD(at offset: Int) -> IFD? {
        guard let count = readUInt16(at: offset) else { return nil }
        var entries: [UInt16: Entry] = [:]
        for i in 0..<Int(count) {
            let eo = offset + 2 + i * 12
            guard eo + 12 <= data.count,
                  let tag = readUInt16(at: eo), let type = readUInt16(at: eo + 2),
                  let cnt = readUInt32(at: eo + 4), let vo = readUInt32(at: eo + 8) else { return nil }
            entries[tag] = Entry(type: type, count: Int(cnt), valueOffset: Int(vo), entryOffset: eo)
        }
        let nextRaw = readUInt32(at: offset + 2 + Int(count) * 12) ?? 0
        return IFD(entries: entries, nextOffset: nextRaw > 0 ? Int(nextRaw) : nil, reader: self)
    }

    static func typeSize(_ type: UInt16) -> Int {
        switch type { case 1, 2, 6, 7: return 1; case 3, 8: return 2; case 4, 9, 11: return 4; case 5, 10, 12: return 8; default: return 1 }
    }
    func entryDataOffset(_ e: Entry) -> Int {
        e.count * Self.typeSize(e.type) <= 4 ? e.entryOffset + 8 : e.valueOffset
    }
    func srationals(entry e: Entry) -> [Double] {
        let base = entryDataOffset(e)
        guard e.type == 10 else { return rationals(entry: e) }
        return (0..<e.count).map { i in
            let n = readUInt32(at: base + i * 8).map { Int32(bitPattern: $0) } ?? 0
            let d = readUInt32(at: base + i * 8 + 4).map { Int32(bitPattern: $0) } ?? 0
            return d != 0 ? Double(n) / Double(d) : 0
        }
    }
    func uint16s(entry e: Entry) -> [UInt16] {
        let base = entryDataOffset(e)
        return (0..<e.count).compactMap { readUInt16(at: base + $0 * 2) }
    }
    func uint32s(entry e: Entry) -> [UInt32]? {
        let base = entryDataOffset(e)
        return (0..<e.count).compactMap { readUInt32(at: base + $0 * 4) }
    }
    func rationals(entry e: Entry) -> [Double] {
        let base = entryDataOffset(e)
        switch e.type {
        case 5, 10:
            return (0..<e.count).map { i in
                let n = readUInt32(at: base + i * 8) ?? 0
                let d = readUInt32(at: base + i * 8 + 4) ?? 0
                return d != 0 ? Double(n) / Double(d) : 0
            }
        case 3: return uint16s(entry: e).map(Double.init)
        case 4: return (uint32s(entry: e) ?? []).map(Double.init)
        case 11:
            return (0..<e.count).map { i in
                guard let bits = readUInt32(at: base + i * 4) else { return 0 }
                return Double(Float(bitPattern: bits))
            }
        default: return []
        }
    }
    func string(entry e: Entry) -> String? {
        let base = entryDataOffset(e)
        guard base + e.count <= data.count else { return nil }
        let sub = data.subdata(in: base..<(base + e.count))
        return String(data: sub, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(["\0", " ", "\n", "\r"]))
    }
    func dataSlice(offset: Int, count: Int) -> Data? {
        guard offset >= 0, count > 0, offset + count <= data.count else { return nil }
        return data.subdata(in: offset..<(offset + count))
    }
}
