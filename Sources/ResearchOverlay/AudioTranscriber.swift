import Foundation
import Speech
import ScreenCaptureKit

// The request is accessed only on the serial sample queue. State changes are
// serialized through that same queue so ending recognition cannot race append.
final class AudioTranscriber: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "research.audio")
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stream: SCStream?
    var onText: ((String, Bool) -> Void)?
    var onError: ((String) -> Void)?

    @MainActor func start() async throws {
        let authorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard authorized else { throw ChatFailure.configuration("Allow Speech Recognition in System Settings → Privacy & Security.") }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw ChatFailure.configuration("English speech recognition is unavailable on this Mac.")
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw ChatFailure.configuration("On-device English recognition is unavailable. Install the English dictation language in System Settings and try again.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw ChatFailure.configuration("No display is available for system audio capture.") }
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48000
        configuration.channelCount = 1
        // Only audio output is registered. No screen frames are stored or sent.
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let audioRequest = SFSpeechAudioBufferRecognitionRequest()
        audioRequest.requiresOnDeviceRecognition = true
        audioRequest.shouldReportPartialResults = true
        queue.sync { request = audioRequest }
        task = recognizer.recognitionTask(with: audioRequest) { [weak self] result, error in
            if let result { self?.onText?(result.bestTranscription.formattedString, result.isFinal) }
            if let error { self?.onError?(error.localizedDescription) }
        }
        let capture = SCStream(filter: filter, configuration: configuration, delegate: self)
        try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        stream = capture
        do { try await capture.startCapture() }
        catch { await stop(); throw error }
    }

    @MainActor func stop() async {
        let capture = stream
        stream = nil
        try? await capture?.stopCapture()
        queue.sync { request?.endAudio(); request = nil }
        task?.cancel()
        task = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        request?.appendAudioSampleBuffer(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError?(error.localizedDescription)
    }
}
