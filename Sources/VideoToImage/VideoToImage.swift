import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct VideoToImageError: LocalizedError {
    public let message: String

    public var errorDescription: String? {
        message
    }

    public init(_ message: String) {
        self.message = message
    }
}

public struct FrameExtractionProgress {
    public let currentFrame: Int
    public let totalFrames: Int
    public let timestamp: Double

    public var percentage: Double {
        Double(currentFrame) / Double(totalFrames)
    }

    public init(currentFrame: Int, totalFrames: Int, timestamp: Double) {
        self.currentFrame = currentFrame
        self.totalFrames = totalFrames
        self.timestamp = timestamp
    }
}

public struct FrameExtractionOptions {
    public var framesPerSecond: Double?
    public var jpegQuality: Double
    public var outputFormat: OutputFormat

    public enum OutputFormat {
        case jpeg
        case png
    }

    public init(
        framesPerSecond: Double? = nil,
        jpegQuality: Double = 0.92,
        outputFormat: OutputFormat = .jpeg
    ) {
        self.framesPerSecond = framesPerSecond
        self.jpegQuality = jpegQuality
        self.outputFormat = outputFormat
    }
}

public final class VideoToImage {
    private let asset: AVAsset
    private let track: AVAssetTrack
    private let generator: AVAssetImageGenerator

    public var duration: Double {
        asset.duration.seconds
    }

    public var naturalSize: CGSize {
        track.naturalSize
    }

    public var nominalFrameRate: Float {
        track.nominalFrameRate
    }

    public init(url: URL) async throws {
        let asset = AVAsset(url: url)

        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoToImageError("No video track found in the provided asset")
        }

        self.asset = asset
        self.track = track

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        self.generator = generator
    }

    public func extractFrames(
        to outputDirectory: URL,
        options: FrameExtractionOptions = FrameExtractionOptions(),
        progress: ((FrameExtractionProgress) -> Void)? = nil
    ) async throws -> Int {
        let fps = options.framesPerSecond ?? (nominalFrameRate > 0 ? Double(nominalFrameRate) : 30.0)
        guard fps > 0 else {
            throw VideoToImageError("Frame rate must be greater than zero")
        }

        let frameDuration = CMTime(seconds: 1.0 / fps, preferredTimescale: 600)
        let duration = asset.duration

        guard duration.isValid && duration.seconds > 0 else {
            throw VideoToImageError("Video duration is invalid or zero")
        }

        var times: [CMTime] = []
        var cursor = CMTime.zero
        while cursor < duration {
            times.append(cursor)
            cursor = cursor + frameDuration
        }
        times.append(duration)

        try FileManager.default.createDirectory(
            at: outputDirectory,
            withIntermediateDirectories: true
        )

        var frameIndex = 0
        let totalFrames = times.count

        return try await withCheckedThrowingContinuation { continuation in
            for time in times {
                autoreleasepool {
                    do {
                        let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
                        let filename = String(format: "frame_%06d.\(options.outputFormat.fileExtension)", frameIndex)
                        let destination = outputDirectory.appendingPathComponent(filename)
                        try writeImage(cgImage, to: destination, options: options)

                        frameIndex += 1

                        if let progress {
                            let progressInfo = FrameExtractionProgress(
                                currentFrame: frameIndex,
                                totalFrames: totalFrames,
                                timestamp: time.seconds
                            )
                            progress(progressInfo)
                        }
                    } catch {
                        continuation.resume(throwing: error)
                        return
                    }
                }
            }
            continuation.resume(returning: frameIndex)
        }
    }

    public func extractFrame(at time: Double) async throws -> CGImage {
        let cmTime = CMTime(seconds: time, preferredTimescale: 600)
        return try await withCheckedThrowingContinuation { continuation in
            do {
                let image = try generator.copyCGImage(at: cmTime, actualTime: nil)
                continuation.resume(returning: image)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    public func extractFrames(
        at times: [Double]
    ) async throws -> [CGImage] {
        var images: [CGImage] = []

        for time in times {
            let cmTime = CMTime(seconds: time, preferredTimescale: 600)
            let image = try await withCheckedThrowingContinuation { continuation in
                do {
                    let img = try generator.copyCGImage(at: cmTime, actualTime: nil)
                    continuation.resume(returning: img)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            images.append(image)
        }

        return images
    }

    private func writeImage(
        _ image: CGImage,
        to url: URL,
        options: FrameExtractionOptions
    ) throws {
        let uti: String
        var imageOptions: [CFString: Any] = [:]

        switch options.outputFormat {
        case .jpeg:
            uti = UTType.jpeg.identifier
            imageOptions[kCGImageDestinationLossyCompressionQuality] = options.jpegQuality
        case .png:
            uti = UTType.png.identifier
        }

        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            uti as CFString,
            1,
            nil
        ) else {
            throw VideoToImageError("Could not create image destination for \(url.path)")
        }

        CGImageDestinationAddImage(destination, image, imageOptions as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw VideoToImageError("Failed to write image to \(url.path)")
        }
    }
}

extension FrameExtractionOptions.OutputFormat {
    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        }
    }
}
