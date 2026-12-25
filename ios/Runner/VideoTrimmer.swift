import AVFoundation
import Flutter
import Photos
import UIKit

/// Trims videos of the photo library into a new video, keeping the date,
/// location and favorite status of the original.
class VideoTrimmer: NSObject {

    static let shared = VideoTrimmer()

    private override init() {
        super.init()
    }

    func setupMethodChannel(with binaryMessenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(
            name: "video_trimmer",
            binaryMessenger: binaryMessenger
        )
        channel.setMethodCallHandler { [weak self] call, result in
            self?.handleMethodCall(call, result: result)
        }
    }

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "frames" || call.method == "trim" else {
            result(FlutterMethodNotImplemented)
            return
        }

        let args = call.arguments as? [String: Any]
        guard
            let id = args?["id"] as? String,
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        else {
            result(error("Video not found"))
            return
        }

        if call.method == "frames" {
            loadFrames(of: asset, count: args?["count"] as? Int ?? 10, result: result)
            return
        }

        guard
            let startMs = args?["startMs"] as? Int,
            let endMs = args?["endMs"] as? Int
        else {
            result(error("Expected 'startMs' and 'endMs'"))
            return
        }
        let range = CMTimeRange(
            start: CMTime(value: CMTimeValue(startMs), timescale: 1000),
            end: CMTime(value: CMTimeValue(endMs), timescale: 1000)
        )
        // Passthrough copies the original quality without re-encoding.
        export(asset, range: range, preset: AVAssetExportPresetPassthrough) { exported in
            switch exported {
            case .success(let url):
                self.save(url, like: asset, result: result)
            case .failure:
                self.export(asset, range: range, preset: AVAssetExportPresetHighestQuality) {
                    switch $0 {
                    case .success(let url):
                        self.save(url, like: asset, result: result)
                    case .failure(let failure):
                        self.reply(result, self.error(failure.localizedDescription))
                    }
                }
            }
        }
    }

    private func error(_ message: String) -> FlutterError {
        return FlutterError(code: "video_trimmer", message: message, details: nil)
    }

    private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
        DispatchQueue.main.async { result(value) }
    }

    private func requestOptions() -> PHVideoRequestOptions {
        let options = PHVideoRequestOptions()
        options.version = .current
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        return options
    }

    private func loadFrames(of asset: PHAsset, count: Int, result: @escaping FlutterResult) {
        PHImageManager.default().requestAVAsset(forVideo: asset, options: requestOptions()) {
            video, _, _ in
            guard let video = video else {
                self.reply(result, self.error("Could not load the video"))
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let generator = AVAssetImageGenerator(asset: video)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 0, height: 160)
                let seconds = CMTimeGetSeconds(video.duration)
                let frames = (0..<count).compactMap { index -> FlutterStandardTypedData? in
                    let position = seconds * (Double(index) + 0.5) / Double(count)
                    let time = CMTime(seconds: position, preferredTimescale: 600)
                    guard
                        let image = try? generator.copyCGImage(at: time, actualTime: nil),
                        let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
                    else { return nil }
                    return FlutterStandardTypedData(bytes: data)
                }
                self.reply(result, frames)
            }
        }
    }

    private func export(
        _ asset: PHAsset,
        range: CMTimeRange,
        preset: String,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        PHImageManager.default().requestExportSession(
            forVideo: asset,
            options: requestOptions(),
            exportPreset: preset
        ) { session, info in
            let unknown = NSError(
                domain: "video_trimmer",
                code: 0,
                userInfo: [NSLocalizedDescriptionKey: "Could not export the video"]
            )
            guard let session = session, session.supportedFileTypes.contains(.mov) else {
                completion(.failure(info?[PHImageErrorKey] as? Error ?? unknown))
                return
            }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mov")
            session.outputURL = url
            session.outputFileType = .mov
            session.timeRange = range
            session.exportAsynchronously {
                if session.status == .completed {
                    completion(.success(url))
                } else {
                    try? FileManager.default.removeItem(at: url)
                    completion(.failure(session.error ?? unknown))
                }
            }
        }
    }

    private func save(_ url: URL, like original: PHAsset, result: @escaping FlutterResult) {
        var id: String?
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: nil)
            request.creationDate = original.creationDate
            request.location = original.location
            request.isFavorite = original.isFavorite
            id = request.placeholderForCreatedAsset?.localIdentifier
        }) { success, failure in
            try? FileManager.default.removeItem(at: url)
            if success, let id = id {
                self.reply(result, id)
            } else {
                self.reply(
                    result,
                    self.error(failure?.localizedDescription ?? "Could not save the video")
                )
            }
        }
    }
}
