import AppKit
import CoreGraphics
import Foundation
import Vision

struct OCRLineItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    let topLeftNormalizedRect: CGRect
}

struct SensitiveTextMatch: Equatable, Sendable {
    let category: String
    let value: String
    let topLeftNormalizedRect: CGRect
}

struct OCRScanOutput: Sendable {
    let fullText: String
    let lines: [OCRLineItem]
    let sensitiveMatches: [SensitiveTextMatch]
}

enum VisionService {
    private struct PatternRule {
        let category: String
        let regex: NSRegularExpression
        let captureGroup: Int
    }

    private static let rules: [PatternRule] = {
        let specs: [(String, String, Int)] = [
            // Emails (tolerates minor OCR whitespace around @)
            ("Email", #"[A-Za-z0-9._%+\-]+\s*@\s*[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, 0),
            // IPv4 (with optional port)
            ("IP Address", #"\b(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\s*\.\s*(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}(?::\d{2,5})?\b"#, 0),
            // Known API key / token prefixes (OpenAI, Stripe, GitHub, Google, AWS, Slack, Anthropic, Tavily, JWT)
            ("API Key", #"(?:sk|pk|rk|tvly|whsec)-[A-Za-z0-9_\-]{8,}|(?:ghp|gho|ghu|ghs|ghr|github_pat)_[A-Za-z0-9_]{12,}|AIza[0-9A-Za-z_\-]{16,}|AKIA[0-9A-Z]{12,}|xox[baprs]-[0-9A-Za-z\-]{10,}|eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}(?:\.[A-Za-z0-9_\-]*)?"#, 0),
            // Key-value secrets in terminals, .env files, headers, or UI forms (captures only group 1 = the secret value!)
            ("Secret", #"(?i)(?:api[_\-\s]?key|secret[_\-\s]?key|access[_\-\s]?token|auth[_\-\s]?token|client[_\-\s]?secret|password|passwd|pwd|bearer)\s*(?:[:=]\s*|\s+)(['\"]?[A-Za-z0-9._\-/+=$!@#%^&*~]{6,}['\"]?)"#, 1),
            // Credit / Debit card numbers (13-19 digits separated by single optional space or dash; linear-time regex)
            ("Card Number", #"\b\d(?:[ \-]?\d){12,18}\b"#, 0),
            // International / formatted phone numbers (e.g. +1 (555) 234-5678, +62 812-3456-7890)
            ("Phone", #"(?:\+\d{1,3}[\s.\-]?)?\(?\d{3}\)?[\s.\-]\d{3,4}[\s.\-]\d{4}\b"#, 0)
        ]
        return specs.compactMap { cat, pat, grp in
            guard let rx = try? NSRegularExpression(pattern: pat, options: []) else { return nil }
            return PatternRule(category: cat, regex: rx, captureGroup: grp)
        }
    }()

    /// Runs VisionKit OCR off the main thread on a Sendable `CGImage`.
    static func scanCGImageAsync(_ cgImage: CGImage) async -> OCRScanOutput {
        await Task.detached(priority: .userInitiated) {
            scanCGImageSync(cgImage)
        }.value
    }

    static func scanCGImageSync(_ cgImage: CGImage) -> OCRScanOutput {
        // Downscale oversized 5K+ screenshots to <= 2400px before OCR (normalized bounding boxes are resolution-independent).
        let ocrImage: CGImage
        let longest = max(cgImage.width, cgImage.height)
        if longest > 2400 {
            let scale = 2400.0 / CGFloat(longest)
            let w = max(1, Int((CGFloat(cgImage.width) * scale).rounded()))
            let h = max(1, Int((CGFloat(cgImage.height) * scale).rounded()))
            if let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: ImageAnalyzer.sharedSRGBColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                ocrImage = ctx.makeImage() ?? cgImage
            } else {
                ocrImage = cgImage
            }
        } else {
            ocrImage = cgImage
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // CRITICAL: Disable dictionary spell-correction so emails, API keys, tokens, and IPs are read verbatim!
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004

        let handler = VNImageRequestHandler(cgImage: ocrImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            request.recognitionLevel = .fast
            try? handler.perform([request])
        }

        let observations = request.results ?? []
        // Strict weak ordering by Y descending, then group into visual rows (within 0.018) sorted strictly by X ascending.
        let ySorted = observations.sorted { a, b in
            if a.boundingBox.maxY != b.boundingBox.maxY {
                return a.boundingBox.maxY > b.boundingBox.maxY
            }
            return a.boundingBox.minX < b.boundingBox.minX
        }
        var sorted: [VNRecognizedTextObservation] = []
        sorted.reserveCapacity(ySorted.count)
        var currentRow: [VNRecognizedTextObservation] = []
        var rowAnchorMaxY: CGFloat = 0
        for obs in ySorted {
            if currentRow.isEmpty {
                currentRow = [obs]
                rowAnchorMaxY = obs.boundingBox.maxY
            } else if abs(rowAnchorMaxY - obs.boundingBox.maxY) <= 0.018 {
                currentRow.append(obs)
            } else {
                currentRow.sort { $0.boundingBox.minX < $1.boundingBox.minX }
                sorted.append(contentsOf: currentRow)
                currentRow = [obs]
                rowAnchorMaxY = obs.boundingBox.maxY
            }
        }
        if !currentRow.isEmpty {
            currentRow.sort { $0.boundingBox.minX < $1.boundingBox.minX }
            sorted.append(contentsOf: currentRow)
        }

        var recognizedLines: [OCRLineItem] = []
        var sensitiveHits: [SensitiveTextMatch] = []

        for obs in sorted {
            guard let candidate = obs.topCandidates(1).first else { continue }
            let str = candidate.string
            let lineRect = toTopLeftNormalized(obs.boundingBox)
            recognizedLines.append(OCRLineItem(text: str, topLeftNormalizedRect: lineRect))

            let matchesForLine = detectSensitiveMatches(
                in: str,
                lineRect: lineRect,
                visionLineBox: obs.boundingBox,
                boundingBoxLookup: { range in
                    guard let boxObs = try? candidate.boundingBox(for: range) else { return nil }
                    return boxObs.boundingBox
                }
            )
            sensitiveHits.append(contentsOf: matchesForLine)
        }

        let joined = recognizedLines.map(\.text).joined(separator: "\n")
        return OCRScanOutput(fullText: joined, lines: recognizedLines, sensitiveMatches: sensitiveHits)
    }

    /// Pure substring matcher + bounding-box resolver (also directly unit-testable).
    static func detectSensitiveMatches(
        in str: String,
        lineRect: CGRect,
        visionLineBox: CGRect,
        boundingBoxLookup: (Range<String.Index>) -> CGRect?
    ) -> [SensitiveTextMatch] {
        var hits: [SensitiveTextMatch] = []
        let nsRange = NSRange(str.startIndex..<str.endIndex, in: str)
        var coveredRanges: [NSRange] = []

        for rule in rules {
            let matches = rule.regex.matches(in: str, options: [], range: nsRange)
            for m in matches {
                let targetNSRange = (rule.captureGroup < m.numberOfRanges)
                    ? m.range(at: rule.captureGroup)
                    : m.range
                guard targetNSRange.location != NSNotFound,
                      targetNSRange.length > 0,
                      let swiftRange = Range(targetNSRange, in: str) else {
                    continue
                }

                // Avoid duplicate overlapping matches on the same characters (e.g. API Key + Secret value)
                if coveredRanges.contains(where: { NSIntersectionRange($0, targetNSRange).length > targetNSRange.length / 2 }) {
                    continue
                }

                let matchedValue = String(str[swiftRange])
                if rule.category == "Card Number" {
                    let digitsOnly = matchedValue.filter(\.isNumber)
                    if digitsOnly.count < 13 || digitsOnly.count > 19 {
                        continue
                    }
                }

                let resolvedTopLeft: CGRect
                if let rawVisionSubBox = boundingBoxLookup(swiftRange),
                   rawVisionSubBox.width > 0.004,
                   rawVisionSubBox.height > 0.003,
                   visionLineBox.insetBy(dx: -0.06, dy: -0.06).intersects(rawVisionSubBox) {
                    let subTopLeft = toTopLeftNormalized(rawVisionSubBox)
                    // Ensure full line ascender/descender height is covered so characters never peek out
                    let minY = min(subTopLeft.minY, lineRect.minY)
                    let maxY = max(subTopLeft.maxY, lineRect.maxY)
                    let combined = CGRect(
                        x: subTopLeft.minX,
                        y: minY,
                        width: subTopLeft.width,
                        height: maxY - minY
                    )
                    resolvedTopLeft = expandSlightly(combined)
                } else {
                    // Proportional fallback within observation line box
                    let totalCount = max(1, str.count)
                    let startOffset = str.distance(from: str.startIndex, to: swiftRange.lowerBound)
                    let length = str.distance(from: swiftRange.lowerBound, to: swiftRange.upperBound)
                    let fracStart = CGFloat(startOffset) / CGFloat(totalCount)
                    let fracWidth = CGFloat(length) / CGFloat(totalCount)
                    let est = CGRect(
                        x: lineRect.minX + fracStart * lineRect.width,
                        y: lineRect.minY,
                        width: max(0.02, fracWidth * lineRect.width),
                        height: lineRect.height
                    )
                    resolvedTopLeft = expandSlightly(est)
                }

                coveredRanges.append(targetNSRange)
                hits.append(
                    SensitiveTextMatch(
                        category: rule.category,
                        value: matchedValue,
                        topLeftNormalizedRect: resolvedTopLeft
                    )
                )
            }
        }
        return hits
    }

    static func toTopLeftNormalized(_ visionRect: CGRect) -> CGRect {
        CGRect(
            x: visionRect.minX,
            y: 1.0 - visionRect.maxY,
            width: visionRect.width,
            height: visionRect.height
        )
    }

    private static func expandSlightly(_ rect: CGRect) -> CGRect {
        let padX: CGFloat = 0.008
        let padY: CGFloat = 0.007
        let minX = max(0.0, rect.minX - padX)
        let minY = max(0.0, rect.minY - padY)
        let maxX = min(1.0, rect.maxX + padX)
        let maxY = min(1.0, rect.maxY + padY)
        return CGRect(x: minX, y: minY, width: max(0.012, maxX - minX), height: max(0.012, maxY - minY))
    }
}
