import AVFoundation

// Each recording owns a fresh session. Session work never blocks the menu or
// hotkey handler. Sample callbacks finish before the buffer leaves this object.
final class Recording: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    static let limit = 300
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "tinyvoice.capture")
    private let samples = DispatchQueue(label: "tinyvoice.samples")
    private let output = AVCaptureAudioDataOutput()
    private var data = Data()
    private var failed = false
    private var onError: (() -> Void)?
    private var observers: [NSObjectProtocol] = []

    func start(device: AVCaptureDevice, error: @escaping () -> Void) {
        sessionQueue.async { [self] in
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                DispatchQueue.main.async(execute: error)
                return
            }
            session.addInput(input)
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
            ]
            guard session.canAddOutput(output) else {
                DispatchQueue.main.async(execute: error)
                return
            }
            onError = error
            output.setSampleBufferDelegate(self, queue: samples)
            session.addOutput(output)
            let center = NotificationCenter.default
            for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                observers.append(center.addObserver(forName: name, object: session, queue: .main) { _ in error() })
            }
            observers.append(center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification,
                                                object: device, queue: .main) { _ in error() })
            session.startRunning()
            if !session.isRunning { DispatchQueue.main.async(execute: error) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !failed else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let format = buffer.formatDescription?.audioStreamBasicDescription,
              format.mSampleRate == 16000, format.mChannelsPerFrame == 1,
              format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 16,
              let bytes = buffer.dataBuffer else { return fail() }
        let length = min(CMBlockBufferGetDataLength(bytes), Self.limit * 32000 - data.count)
        guard length > 0 else { return }
        var chunk = Data(count: length)
        let status = chunk.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(bytes, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
        }
        guard status == noErr else { return fail() }
        data.append(chunk)
    }

    private func fail() {
        failed = true
        if let onError { DispatchQueue.main.async(execute: onError) }
    }

    func stop(_ finished: @escaping (Data?) -> Void) {
        sessionQueue.async { [self] in
            session.stopRunning()
            output.setSampleBufferDelegate(nil, queue: nil)
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            samples.async { [self] in
                let result = failed ? nil : data
                DispatchQueue.main.async { finished(result) }
            }
        }
    }
}
