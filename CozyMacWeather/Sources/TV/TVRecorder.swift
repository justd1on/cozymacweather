import AVFoundation
import ScreenCaptureKit

/// Cozy TV, step 1: records the scene — only the wallpaper, the desktop widgets and the app's own layers (no other
/// app's windows, no Dock, no menu bar, no pointer) — straight from the display into a 4K file, with the app's sound.
final class TVRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let size = CGSize(width: 3840, height: 2160)

    private let url: URL
    private let seconds: Double
    private let queue = DispatchQueue(label: "cozytv.capture")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var first: CMTime?
    private var stopped = false
    private var completion: ((Error?) -> Void)?
    /// 0…1 as the recording goes (called on a background queue).
    var onProgress: ((Double) -> Void)?

    init(url: URL, seconds: Double) {
        self.url = url
        self.seconds = seconds
    }

    func start(display: SCDisplay, windows: [SCWindow], sourceRect: CGRect, completion: @escaping (Error?) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 60_000_000, AVVideoExpectedSourceFrameRateKey: 30],
        ])
        video.expectsMediaDataInRealTime = true
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
        ])
        audio.expectsMediaDataInRealTime = true
        writer.add(video); writer.add(audio)
        self.writer = writer; videoIn = video; audioIn = audio
        self.completion = completion

        let config = SCStreamConfiguration()
        config.width = Int(Self.size.width); config.height = Int(Self.size.height)
        config.sourceRect = sourceRect
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = false
        config.queueDepth = 8
        config.backgroundColor = .black
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = false // the app's own sounds are the point
        config.sampleRate = 48_000; config.channelCount = 2

        let stream = SCStream(filter: SCContentFilter(display: display, including: windows), configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        self.stream = stream
        try await stream.startCapture()
        // A scene with nothing moving delivers no new frames: the clock ends the recording then.
        queue.asyncAfter(deadline: .now() + seconds + 3) { [weak self] in self?.stop(nil) }
    }

    /// Stops early (the user cancelled): the file is thrown away.
    func cancel() {
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.stopped = true
            self.stream?.stopCapture(completionHandler: nil)
            self.writer?.cancelWriting()
            try? FileManager.default.removeItem(at: self.url)
            self.completion = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !stopped, sample.isValid, let writer else { return }
        switch type {
        case .screen:
            guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            let pts = sample.presentationTimeStamp
            if first == nil {
                guard writer.startWriting() else { stop(writer.error); return }
                writer.startSession(atSourceTime: pts)
                first = pts
            }
            if videoIn?.isReadyForMoreMediaData == true { videoIn?.append(sample) }
            let t = (pts - first!).seconds
            onProgress?(min(t / seconds, 1))
            if t >= seconds { stop(nil) }
        case .audio:
            guard let first, sample.presentationTimeStamp >= first, audioIn?.isReadyForMoreMediaData == true else { return }
            audioIn?.append(sample)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [weak self] in self?.stop(error) }
    }

    /// (on `queue`)
    private func stop(_ error: Error?) {
        guard !stopped else { return }
        stopped = true
        stream?.stopCapture(completionHandler: nil)
        let done = completion; completion = nil
        guard let writer, first != nil, writer.status == .writing else {
            writer?.cancelWriting()
            done?(error ?? CocoaError(.fileWriteUnknown))
            return
        }
        videoIn?.markAsFinished(); audioIn?.markAsFinished()
        writer.finishWriting { done?(writer.error ?? error) }
    }
}

/// Cozy TV, step 2: turns the recording into a loop that never shows its seam — its last seconds fade into its first
/// ones — encoded as H.264 4K MP4 (what nearly every TV plays from a USB stick), then repeated to a longer file.
enum TVLooper {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// `raw` (loop + fade seconds long) → `out`, one seamless loop. `progress` 0…1 (background queue).
    static func makeLoop(from raw: URL, to out: URL, fade: Double, progress: @escaping (Double) -> Void) async throws {
        let asset = AVURLAsset(url: raw)
        let duration = try await asset.load(.duration)
        let F = CMTime(seconds: fade, preferredTimescale: 600)
        let L = duration - F
        guard L.seconds > fade * 3, let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure(errorDescription: "The recording came out too short.")
        }
        let fadeRange = CMTimeRange(start: L - F, duration: F)

        let comp = AVMutableComposition()
        guard let vA = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let vB = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure(errorDescription: "Couldn't put the video together.")
        }
        // A: the recording from F on. B: its first F seconds, over A's end, fading in.
        try vA.insertTimeRange(CMTimeRange(start: F, duration: L), of: sourceVideo, at: .zero)
        try vB.insertTimeRange(CMTimeRange(start: .zero, duration: F), of: sourceVideo, at: L - F)

        let main = AVMutableVideoCompositionInstruction()
        main.timeRange = CMTimeRange(start: .zero, duration: L - F)
        main.layerInstructions = [AVMutableVideoCompositionLayerInstruction(assetTrack: vA)]
        let blend = AVMutableVideoCompositionInstruction()
        blend.timeRange = fadeRange
        let fadeIn = AVMutableVideoCompositionLayerInstruction(assetTrack: vB)
        fadeIn.setOpacityRamp(fromStartOpacity: 0, toEndOpacity: 1, timeRange: fadeRange)
        blend.layerInstructions = [fadeIn, AVMutableVideoCompositionLayerInstruction(assetTrack: vA)]
        let video = AVMutableVideoComposition()
        video.renderSize = TVRecorder.size
        video.frameDuration = CMTime(value: 1, timescale: 30)
        video.instructions = [main, blend]

        // The sound crossfades the same way (if there is any of it, all the way through).
        var audioTracks: [AVMutableCompositionTrack] = []
        let mix = AVMutableAudioMix()
        if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first,
           try await sourceAudio.load(.timeRange).duration.seconds >= duration.seconds - 0.5,
           let aA = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
           let aB = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            do {
                try aA.insertTimeRange(CMTimeRange(start: F, duration: L), of: sourceAudio, at: .zero)
                try aB.insertTimeRange(CMTimeRange(start: .zero, duration: F), of: sourceAudio, at: L - F)
                let out = AVMutableAudioMixInputParameters(track: aA)
                out.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: fadeRange)
                let into = AVMutableAudioMixInputParameters(track: aB)
                into.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: fadeRange)
                mix.inputParameters = [out, into]
                audioTracks = [aA, aB]
            } catch {
                comp.removeTrack(aA); comp.removeTrack(aB)
            }
        }

        let reader = try AVAssetReader(asset: comp)
        reader.timeRange = CMTimeRange(start: .zero, duration: L)
        let videoOut = AVAssetReaderVideoCompositionOutput(videoTracks: [vA, vB], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        videoOut.videoComposition = video
        reader.add(videoOut)
        var audioOut: AVAssetReaderAudioMixOutput?
        if !audioTracks.isEmpty {
            let o = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ])
            o.audioMix = mix
            reader.add(o)
            audioOut = o
        }

        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: TVRecorder.size.width, AVVideoHeightKey: TVRecorder.size.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 24_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalKey: 60,
            ],
        ])
        writer.add(videoIn)
        var audioIn: AVAssetWriterInput?
        if audioOut != nil {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000,
            ])
            writer.add(i)
            audioIn = i
        }
        guard reader.startReading() else { throw reader.error ?? Failure(errorDescription: "Couldn't read the recording.") }
        guard writer.startWriting() else { throw writer.error ?? Failure(errorDescription: "Couldn't write the video.") }
        writer.startSession(atSourceTime: .zero)

        let total = L.seconds
        nonisolated(unsafe) let audio = audioOut.map { ($0, audioIn!) }
        async let videoDone: Void = pump(videoOut, into: videoIn, label: "cozytv.video") { t in progress(min(t / total, 1)) }
        if let (output, input) = audio { await pump(output, into: input, label: "cozytv.audio") { _ in } }
        await videoDone

        if reader.status == .failed { writer.cancelWriting(); throw reader.error ?? Failure(errorDescription: "Couldn't read the recording.") }
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? Failure(errorDescription: "Couldn't write the video.") }
    }

    /// Copies samples from a reader output into a writer input until the reader runs out.
    private static func pump(_ output: AVAssetReaderOutput, into input: AVAssetWriterInput, label: String,
                             progress: @escaping (Double) -> Void) async {
        nonisolated(unsafe) let output = output, input = input
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            input.requestMediaDataWhenReady(on: DispatchQueue(label: label)) {
                while input.isReadyForMoreMediaData, !finished {
                    guard let sample = output.copyNextSampleBuffer() else {
                        finished = true
                        input.markAsFinished()
                        done.resume()
                        return
                    }
                    input.append(sample)
                    progress(sample.presentationTimeStamp.seconds)
                }
            }
        }
    }

    /// Plays the loop `times` over in one file, without encoding it again (a TV that can't repeat a file still runs long).
    static func repeatLoop(_ loop: URL, times: Int, to out: URL) async throws {
        let asset = AVURLAsset(url: loop)
        let duration = try await asset.load(.duration)
        let comp = AVMutableComposition()
        for _ in 0..<times {
            try await comp.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: asset, at: comp.duration)
        }
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else {
            throw Failure(errorDescription: "Couldn't save the video.")
        }
        try? FileManager.default.removeItem(at: out)
        export.outputURL = out
        export.outputFileType = .mp4
        await export.export()
        if export.status != .completed { throw export.error ?? Failure(errorDescription: "Couldn't save the video.") }
    }
}
