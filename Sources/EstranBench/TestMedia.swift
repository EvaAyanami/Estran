import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Writes media with moving detail, so that decoders have real work to do.
enum TestMedia {
    static func video(_ url: URL, width: Int, height: Int, fps: Int, seconds: Int, codec: AVVideoCodecType) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let context = CIContext()
        for index in 0..<(fps * seconds) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == 0, let buffer else {
                throw CocoaError(.fileWriteUnknown)
            }
            context.render(picture(width, height, at: Double(index) / Double(fps)), to: buffer)
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    static func gif(_ url: URL, width: Int, height: Int, frames: Int) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationSetProperties(target, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let context = CIContext()
        for index in 0..<frames {
            let image = picture(width, height, at: Double(index) / 20)
            guard let frame = context.createCGImage(image, from: image.extent) else { continue }
            CGImageDestinationAddImage(target, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]] as CFDictionary)
        }
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func picture(_ width: Int, _ height: Int, at time: Double) -> CIImage {
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
            "inputCenter": CIVector(x: time * 240, y: 0), "inputWidth": 46,
            "inputColor0": CIColor(red: 0.08, green: 0.32, blue: 0.38), "inputColor1": CIColor(red: 0.85, green: 0.74, blue: 0.56),
        ])?.outputImage ?? CIImage.black
        return stripes
            .applyingFilter("CITwirlDistortion", parameters: [
                "inputCenter": CIVector(x: area.midX, y: area.midY),
                "inputRadius": area.width * 0.45, "inputAngle": sin(time) * 3,
            ])
            .cropped(to: area)
    }
}
