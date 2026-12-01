import AVFoundation
import Compression
import CryptoKit
import Flutter
import Foundation

/// iOS port of `android/.../AyahAudioPlayer.kt`.
///
/// Downloads only whole surahs on request. Playback can only open local files
/// whose MD5 matches the hashes shipped in `assets/quran/ayah_resources_v1.json`.
/// Method names, arguments, status keys and error codes match Android, so
/// `lib/core/audio/ayah_audio.dart` needs no platform branches.
final class AyahAudioPlayer: NSObject, AVAudioPlayerDelegate {
  private static let sources = [
    "abdul-basit": "warsh_Abdul_Basit_128kbps",
    "ibrahim": "warsh_ibrahim_aldosary_128kbps",
    "yassin": "warsh_yassin_al_jazaery_64kbps",
  ]
  private static let maxClipBytes: Int64 = 32 * 1024 * 1024
  /// Archive download and total extracted size. The pinned Al-Baqarah
  /// archives reach 168 MB.
  private static let maxArchiveBytes: Int64 = 256 * 1024 * 1024
  private static let maxArchiveEntries = 400

  private struct Clip {
    let name: String
    let file: URL
    let md5: String
  }

  private struct DownloadStatus {
    var state = "idle"
    var reciter = ""
    var surah = 0
    var done = 0
    var total = 0
    var bytes: Int64 = 0
  }

  private let root: URL
  private let worker = DispatchQueue(
    label: "com.iddigitals.thabbit.ayah-audio", qos: .userInitiated, attributes: .concurrent)

  // Download state is shared between the worker queue and the platform thread.
  private let lock = NSLock()
  private var download = DownloadStatus()
  private var cancelled = false
  private var activeTask: URLSessionTask?

  // Playback state is only touched on the main (platform) thread.
  private var player: AVAudioPlayer?
  private var generation = 0
  private var state = "stopped"
  private var playlist: [URL] = []
  private var clipIndex = 0
  private var repeatPlaylist = false
  private var observers: [NSObjectProtocol] = []

  override init() {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    root = support.appendingPathComponent("ayah_audio", isDirectory: true)
    super.init()
    observeAudioSession()
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  // MARK: - Method channel

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let method = call.method
    let args = call.arguments as? [String: Any] ?? [:]
    switch method {
    case "cacheSurah", "deleteSurah":
      worker.async {
        do {
          let items = try self.clips(args, wholeSurah: true)
          if method == "deleteSurah" {
            let busy = self.withLock {
              self.download.state == "downloading"
                && self.download.surah == args["surah"] as? Int
                && self.download.reciter == args["reciter"] as? String
            }
            if busy { throw AyahAudioError("Download is active") }
            for item in items where FileManager.default.fileExists(atPath: item.file.path) {
              try FileManager.default.removeItem(at: item.file)
            }
            DispatchQueue.main.async { result(true) }
          } else {
            var complete = 0
            var bytes: Int64 = 0
            for item in items {
              let file = self.inspect(item.file)
              bytes += file.bytes
              if file.bytes > 0 && file.md5 == item.md5 { complete += 1 }
            }
            let summary: [String: Any] = [
              "saved": complete == items.count, "complete": complete,
              "total": items.count, "bytes": bytes,
            ]
            DispatchQueue.main.async { result(summary) }
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: method, message: error.localizedDescription, details: nil))
          }
        }
      }
    case "downloadSurah":
      let started: Bool = withLock {
        guard download.state != "downloading" else { return false }
        download = DownloadStatus(
          state: "downloading", reciter: args["reciter"] as? String ?? "",
          surah: args["surah"] as? Int ?? 0)
        cancelled = false
        return true
      }
      guard started else {
        result(FlutterError(code: "busy", message: "A download is active", details: nil))
        return
      }
      worker.async {
        do {
          let items = try self.clips(args, wholeSurah: true)
          self.withLock { self.download.total = items.count }
          try self.downloadSurah(items)
          self.withLock { self.download.state = "completed" }
          DispatchQueue.main.async { result(true) }
        } catch {
          let code: String = self.withLock {
            self.download.state = self.cancelled ? "cancelled" : "error"
            return self.download.state
          }
          DispatchQueue.main.async {
            result(FlutterError(code: code, message: error.localizedDescription, details: nil))
          }
        }
      }
    case "cancelDownload":
      let task: URLSessionTask? = withLock {
        cancelled = true
        return activeTask
      }
      task?.cancel()
      result(true)
    case "play":
      stop()
      let request = generation
      state = "loading"
      worker.async {
        do {
          let items = try self.clips(args)
          guard items.allSatisfy({ self.valid($0) }) else {
            throw AyahAudioError("Download the whole surah first")
          }
          DispatchQueue.main.async {
            if request != self.generation {
              result(FlutterError(code: "cancelled", message: "Playback cancelled", details: nil))
            } else if !self.requestFocus() {
              self.state = "error"
              result(FlutterError(code: "focus", message: "Audio is in use", details: nil))
            } else {
              self.playlist = items.map { $0.file }
              self.clipIndex = 0
              self.repeatPlaylist = (args["repeat"] as? Bool) == true
              self.prepare()
              result(true)
            }
          }
        } catch {
          DispatchQueue.main.async {
            if request == self.generation { self.state = "error" }
            result(FlutterError(code: "play", message: error.localizedDescription, details: nil))
          }
        }
      }
    case "pause":
      pause()
      result(true)
    case "resume":
      if state == "paused", requestFocus(), player?.play() == true { state = "playing" }
      result(true)
    case "repeat":
      repeatPlaylist = (args["enabled"] as? Bool) == true
      result(true)
    case "seek":
      if ["playing", "paused", "completed"].contains(state) {
        let milliseconds = max((args["position"] as? Int) ?? 0, 0)
        player?.currentTime = TimeInterval(milliseconds) / 1000
      }
      result(true)
    case "status":
      let active = ["playing", "paused", "completed"].contains(state)
      let duration = active ? Self.milliseconds(player?.duration) : 0
      let position =
        !active ? 0 : (state == "completed" ? duration : Self.milliseconds(player?.currentTime))
      let snapshot = withLock { download }
      result([
        "state": state, "clip": clipIndex, "position": position, "duration": duration,
        "downloadState": snapshot.state, "downloadReciter": snapshot.reciter,
        "downloadSurah": snapshot.surah, "downloadDone": snapshot.done,
        "downloadTotal": snapshot.total, "downloadBytes": snapshot.bytes,
      ] as [String: Any])
    case "stop":
      stop()
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Validation

  private func clips(_ args: [String: Any], wholeSurah: Bool = false) throws -> [Clip] {
    guard let reciter = args["reciter"] as? String, Self.sources[reciter] != nil else {
      throw AyahAudioError("Unknown reciter")
    }
    guard let items = args["clips"] as? [[String: Any]], !items.isEmpty, items.count <= 286 else {
      throw AyahAudioError("Invalid recording list")
    }
    let directory = root.appendingPathComponent(reciter, isDirectory: true)
    var names = Set<String>()
    var clips: [Clip] = []
    for item in items {
      guard let name = item["file"] as? String, let md5 = item["md5"] as? String,
        Self.isRecordingName(name), Self.isMD5(md5),
        let surah = Int(name.prefix(3)), (1...114).contains(surah),
        let ayah = Int(name.dropFirst(3).prefix(3)), (1...286).contains(ayah),
        names.insert(name).inserted
      else { throw AyahAudioError("Invalid recording") }
      clips.append(Clip(name: name, file: directory.appendingPathComponent(name), md5: md5))
    }
    if wholeSurah {
      guard let surah = args["surah"] as? Int, (1...114).contains(surah),
        names.allSatisfy({ Int($0.prefix(3)) == surah }),
        names.compactMap({ Int($0.dropFirst(3).prefix(3)) }).sorted() == Array(1...names.count)
      else { throw AyahAudioError("Invalid surah") }
    }
    return clips
  }

  /// `NNNNNN.mp3` in ASCII digits only.
  private static func isRecordingName(_ name: String) -> Bool {
    let bytes = Array(name.utf8)
    return bytes.count == 10 && bytes[0..<6].allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
      && name.hasSuffix(".mp3")
  }

  private static func isMD5(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    return bytes.count == 32
      && bytes.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
  }

  /// Size and MD5 of a regular file, read in one pass.
  private func inspect(_ file: URL) -> (bytes: Int64, md5: String?) {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory),
      !isDirectory.boolValue, let handle = try? FileHandle(forReadingFrom: file)
    else { return (0, nil) }
    defer { try? handle.close() }
    var md5 = Insecure.MD5()
    var bytes: Int64 = 0
    do {
      while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
        md5.update(data: chunk)
        bytes += Int64(chunk.count)
      }
    } catch {
      return (bytes, nil)
    }
    return (bytes, Self.hex(md5.finalize()))
  }

  private func valid(_ clip: Clip) -> Bool {
    let file = inspect(clip.file)
    return file.bytes > 0 && file.md5 == clip.md5
  }

  // MARK: - Download

  private func downloadSurah(_ items: [Clip]) throws {
    let (reciter, surah) = withLock { (download.reciter, download.surah) }
    guard let directory = Self.sources[reciter] else { throw AyahAudioError("Unknown reciter") }
    try checkActive()
    let number = String(format: "%03ld", surah)
    guard let url = URL(string: "https://everyayah.com/data/warsh/\(directory)/zips/\(number).zip")
    else { throw AyahAudioError("Invalid archive address") }
    let archive = FileManager.default.temporaryDirectory
      .appendingPathComponent("surah-\(reciter)-\(number).zip")
    defer { try? FileManager.default.removeItem(at: archive) }

    let total = items.count
    let fetcher = ArchiveFetcher(destination: archive, maxBytes: Self.maxArchiveBytes) {
      [weak self] written, expected in
      guard let self else { return }
      self.withLock {
        self.download.bytes = written
        guard expected > 0, total > 0 else { return }
        // Extraction starts only after the archive is on disk, so show the
        // transfer as clip progress and leave the last clip for extraction.
        let estimate = Int(Double(total) * Double(written) / Double(expected))
        self.download.done = min(max(self.download.done, estimate), total - 1)
      }
    }
    defer { withLock { activeTask = nil } }
    try fetcher.run(url) { task in
      let cancelNow: Bool = self.withLock {
        self.activeTask = task
        return self.cancelled
      }
      if cancelNow { task.cancel() }
    }
    try checkActive()
    try extract(archive, items)
  }

  private func extract(_ archive: URL, _ items: [Clip]) throws {
    let fileManager = FileManager.default
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    var rootURL = root
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? rootURL.setResourceValues(values)

    let expected = Dictionary(items.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    var extractedBytes: Int64 = 0
    let zip = try ZipArchiveReader(url: archive)
    defer { zip.close() }
    for entry in try zip.entries(limit: Self.maxArchiveEntries) {
      try checkActive()
      // Provider archives include a licence and sometimes 001000.mp3.
      guard !entry.isDirectory, let clip = expected[entry.fileName] else { continue }
      guard seen.insert(entry.fileName).inserted else {
        throw AyahAudioError("Duplicate recording")
      }
      try fileManager.createDirectory(
        at: clip.file.deletingLastPathComponent(), withIntermediateDirectories: true)
      let partial = clip.file.appendingPathExtension("part")
      defer { try? fileManager.removeItem(at: partial) }
      guard fileManager.createFile(atPath: partial.path, contents: nil) else {
        throw AyahAudioError("Cannot save recording")
      }
      let output = try FileHandle(forWritingTo: partial)
      var md5 = Insecure.MD5()
      var bytes: Int64 = 0
      do {
        try zip.extract(entry, isCancelled: { self.isCancelled() }) { chunk in
          bytes += Int64(chunk.count)
          extractedBytes += Int64(chunk.count)
          guard bytes <= Self.maxClipBytes, extractedBytes <= Self.maxArchiveBytes else {
            throw AyahAudioError("Recording is too large")
          }
          md5.update(data: chunk)
          try output.write(contentsOf: chunk)
        }
        try output.close()
      } catch {
        try? output.close()
        throw error
      }
      guard bytes > 0, Self.hex(md5.finalize()) == clip.md5 else {
        throw AyahAudioError("Incomplete recording")
      }
      if fileManager.fileExists(atPath: clip.file.path) {
        try fileManager.removeItem(at: clip.file)
      }
      try fileManager.moveItem(at: partial, to: clip.file)
      let done = seen.count
      withLock { download.done = max(download.done, done) }
    }
    guard seen == Set(expected.keys), items.allSatisfy({ valid($0) }) else {
      throw AyahAudioError("Surah is incomplete")
    }
  }

  private func isCancelled() -> Bool { withLock { cancelled } }

  private func checkActive() throws {
    if isCancelled() { throw AyahAudioError("Download cancelled") }
  }

  // MARK: - Playback

  private func prepare() {
    player?.stop()
    player = nil
    state = "loading"
    do {
      let next = try AVAudioPlayer(contentsOf: playlist[clipIndex])
      next.delegate = self
      player = next
      next.prepareToPlay()
      guard next.play() else { throw AyahAudioError("Cannot start playback") }
      state = "playing"
    } catch {
      player = nil
      state = "error"
      abandonFocus()
    }
  }

  func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
    DispatchQueue.main.async {
      guard finished === self.player else { return }
      guard flag else {
        self.state = "error"
        self.abandonFocus()
        return
      }
      if self.clipIndex + 1 < self.playlist.count {
        self.clipIndex += 1
        self.prepare()
      } else if self.repeatPlaylist {
        self.clipIndex = 0
        self.prepare()
      } else {
        self.state = "completed"
        self.abandonFocus()
      }
    }
  }

  func audioPlayerDecodeErrorDidOccur(_ failed: AVAudioPlayer, error: Error?) {
    DispatchQueue.main.async {
      guard failed === self.player else { return }
      self.state = "error"
      self.abandonFocus()
    }
  }

  private func pause() {
    if state == "playing" {
      player?.pause()
      state = "paused"
      abandonFocus()
    } else if state == "loading" {
      stop()
    }
  }

  func stop() {
    generation += 1
    player?.stop()
    player = nil
    playlist = []
    clipIndex = 0
    state = "stopped"
    abandonFocus()
  }

  /// Equivalent of Android audio focus.
  private func requestFocus() -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      // record_ios switches the shared session to playAndRecord (with
      // defaultToSpeaker) whenever recitation starts. Keep that category so
      // playback can never stop a running microphone stream; otherwise use
      // the media playback category.
      if session.category != .playAndRecord {
        try session.setCategory(.playback, mode: .spokenAudio)
      }
      try session.setActive(true)
      return true
    } catch {
      return false
    }
  }

  private func abandonFocus() {
    let session = AVAudioSession.sharedInstance()
    // Deactivating stops every running audio object, so only release a
    // session this player configured, never the recorder's.
    guard session.category == .playback else { return }
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func observeAudioSession() {
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
      ) { [weak self] note in
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          AVAudioSession.InterruptionType(rawValue: raw) == .began
        else { return }
        self?.pause()
      })
    observers.append(
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
      ) { [weak self] note in
        // Pause instead of switching to the loudspeaker when headphones go away.
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
          AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
        else { return }
        self?.pause()
      })
  }

  // MARK: - Helpers

  private func withLock<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }

  private static func milliseconds(_ seconds: TimeInterval?) -> Int {
    guard let seconds, seconds.isFinite, seconds > 0 else { return 0 }
    return Int(seconds * 1000)
  }

  private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
    digest.map { String(format: "%02x", $0) }.joined()
  }
}

private struct AyahAudioError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// MARK: - Archive download

/// Downloads one archive to `destination`. Redirects are refused, like the
/// Android `HttpURLConnection` with `instanceFollowRedirects = false`.
private final class ArchiveFetcher: NSObject, URLSessionDownloadDelegate {
  private let destination: URL
  private let maxBytes: Int64
  private let progress: (Int64, Int64) -> Void
  private let finished = DispatchSemaphore(value: 0)
  // Only touched on the session's serial delegate queue, then read after `finished`.
  private var failure: Error?
  private var saved = false

  init(destination: URL, maxBytes: Int64, progress: @escaping (Int64, Int64) -> Void) {
    self.destination = destination
    self.maxBytes = maxBytes
    self.progress = progress
  }

  /// Blocks the calling worker thread until the transfer ends.
  func run(_ url: URL, register: (URLSessionTask) -> Void) throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 20
    configuration.timeoutIntervalForResource = 30 * 60
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.urlCache = nil
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let task = session.downloadTask(with: url)
    register(task)
    task.resume()
    finished.wait()
    if let failure { throw failure }
    guard saved else { throw AyahAudioError("Download did not finish") }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    guard totalBytesWritten <= maxBytes, totalBytesExpectedToWrite <= maxBytes else {
      if failure == nil { failure = AyahAudioError("Surah archive is too large") }
      downloadTask.cancel()
      return
    }
    progress(totalBytesWritten, totalBytesExpectedToWrite)
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard failure == nil else { return }
    let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200 else {
      failure = AyahAudioError("Surah archive unavailable (\(status))")
      return
    }
    do {
      let fileManager = FileManager.default
      if fileManager.fileExists(atPath: destination.path) {
        try fileManager.removeItem(at: destination)
      }
      try fileManager.moveItem(at: location, to: destination)
      saved = true
    } catch {
      failure = error
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error, failure == nil { failure = error }
    finished.signal()
  }
}

// MARK: - ZIP reading

private enum ZipArchiveError: LocalizedError {
  case malformed
  case unsupported
  case tooLarge

  var errorDescription: String? {
    switch self {
    case .malformed: return "Invalid archive"
    case .unsupported: return "Unsupported archive entry"
    case .tooLarge: return "Archive has too many entries"
    }
  }
}

/// Minimal reader for the provider's surah archives: stored or deflated
/// entries, located through the central directory (Zip64 aware). Sizes come
/// from the central directory, so entries written with data descriptors work.
private final class ZipArchiveReader {
  struct Entry {
    let path: String
    let flags: UInt16
    let method: UInt16
    let compressedSize: UInt64
    let localHeaderOffset: UInt64

    var isDirectory: Bool { path.hasSuffix("/") }
    var fileName: String { path.components(separatedBy: "/").last ?? path }
  }

  private let handle: FileHandle
  private let size: UInt64

  init(url: URL) throws {
    handle = try FileHandle(forReadingFrom: url)
    size = try handle.seekToEnd()
  }

  func close() { try? handle.close() }

  func entries(limit: Int) throws -> [Entry] {
    guard size >= 22 else { throw ZipArchiveError.malformed }
    let tailLength = Int(min(size, 22 + 0xFFFF))
    let tail = try bytes(at: size - UInt64(tailLength), count: tailLength)
    var eocd = tailLength - 22
    while eocd >= 0, try tail.le(eocd, as: UInt32.self) != 0x0605_4B50 { eocd -= 1 }
    guard eocd >= 0 else { throw ZipArchiveError.malformed }

    var count = UInt64(try tail.le(eocd + 10, as: UInt16.self))
    var directorySize = UInt64(try tail.le(eocd + 12, as: UInt32.self))
    var directoryOffset = UInt64(try tail.le(eocd + 16, as: UInt32.self))
    if count == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
      let locator = eocd - 20
      guard locator >= 0, try tail.le(locator, as: UInt32.self) == 0x0706_4B50 else {
        throw ZipArchiveError.malformed
      }
      let record = try bytes(at: try tail.le(locator + 8, as: UInt64.self), count: 56)
      guard try record.le(0, as: UInt32.self) == 0x0606_4B50 else {
        throw ZipArchiveError.malformed
      }
      count = try record.le(32, as: UInt64.self)
      directorySize = try record.le(40, as: UInt64.self)
      directoryOffset = try record.le(48, as: UInt64.self)
    }
    guard count <= UInt64(limit), directorySize <= 4 * 1024 * 1024 else {
      throw ZipArchiveError.tooLarge
    }

    let directory = try bytes(at: directoryOffset, count: Int(directorySize))
    var entries: [Entry] = []
    var position = 0
    for _ in 0..<Int(count) {
      guard try directory.le(position, as: UInt32.self) == 0x0201_4B50 else {
        throw ZipArchiveError.malformed
      }
      let flags = try directory.le(position + 8, as: UInt16.self)
      let method = try directory.le(position + 10, as: UInt16.self)
      var compressedSize = UInt64(try directory.le(position + 20, as: UInt32.self))
      let uncompressedSize = try directory.le(position + 24, as: UInt32.self)
      let nameLength = Int(try directory.le(position + 28, as: UInt16.self))
      let extraLength = Int(try directory.le(position + 30, as: UInt16.self))
      let commentLength = Int(try directory.le(position + 32, as: UInt16.self))
      var localHeaderOffset = UInt64(try directory.le(position + 42, as: UInt32.self))
      let nameStart = position + 46
      let extraStart = nameStart + nameLength
      let extraEnd = extraStart + extraLength
      let next = extraEnd + commentLength
      guard next <= directory.count else { throw ZipArchiveError.malformed }

      var field = extraStart
      while field + 4 <= extraEnd {
        let id = try directory.le(field, as: UInt16.self)
        let length = try directory.le(field + 2, as: UInt16.self)
        let end = field + 4 + Int(length)
        guard end <= extraEnd else { break }
        if id == 0x0001 {
          // Zip64 fields appear only for values saturated in the fixed header.
          var cursor = field + 4
          if uncompressedSize == 0xFFFF_FFFF { cursor += 8 }
          if compressedSize == 0xFFFF_FFFF, cursor + 8 <= end {
            compressedSize = try directory.le(cursor, as: UInt64.self)
            cursor += 8
          }
          if localHeaderOffset == 0xFFFF_FFFF, cursor + 8 <= end {
            localHeaderOffset = try directory.le(cursor, as: UInt64.self)
          }
        }
        field = end
      }

      entries.append(
        Entry(
          path: String(decoding: directory[nameStart..<extraStart], as: UTF8.self),
          flags: flags, method: method, compressedSize: compressedSize,
          localHeaderOffset: localHeaderOffset))
      position = next
    }
    return entries
  }

  /// Streams the entry's uncompressed bytes to `body`.
  func extract(_ entry: Entry, isCancelled: () -> Bool, into body: (Data) throws -> Void) throws {
    guard entry.flags & 0x0001 == 0 else { throw ZipArchiveError.unsupported }
    let header = try bytes(at: entry.localHeaderOffset, count: 30)
    guard try header.le(0, as: UInt32.self) == 0x0403_4B50 else { throw ZipArchiveError.malformed }
    let nameLength = try header.le(26, as: UInt16.self)
    let extraLength = try header.le(28, as: UInt16.self)
    let dataOffset = entry.localHeaderOffset + 30 + UInt64(nameLength) + UInt64(extraLength)
    guard dataOffset <= size, entry.compressedSize <= size - dataOffset else {
      throw ZipArchiveError.malformed
    }
    try handle.seek(toOffset: dataOffset)
    var remaining = entry.compressedSize

    switch entry.method {
    case 0:
      while remaining > 0 {
        try body(try readChunk(&remaining, limit: 65_536, isCancelled: isCancelled))
      }
    case 8:
      // Compression's zlib algorithm is raw DEFLATE (RFC 1951), as used by ZIP.
      var inflated: [Data] = []
      let filter = try OutputFilter(.decompress, using: .zlib) { data in
        if let data, !data.isEmpty { inflated.append(data) }
      }
      while remaining > 0 {
        // Small input chunks bound how much one write can inflate in memory.
        try filter.write(try readChunk(&remaining, limit: 16_384, isCancelled: isCancelled))
        for piece in inflated { try body(piece) }
        inflated.removeAll(keepingCapacity: true)
      }
      try filter.finalize()
      for piece in inflated { try body(piece) }
    default:
      throw ZipArchiveError.unsupported
    }
  }

  private func readChunk(_ remaining: inout UInt64, limit: Int, isCancelled: () -> Bool) throws
    -> Data
  {
    if isCancelled() { throw AyahAudioError("Download cancelled") }
    let length = Int(min(remaining, UInt64(limit)))
    guard let chunk = try handle.read(upToCount: length), chunk.count == length else {
      throw ZipArchiveError.malformed
    }
    remaining -= UInt64(length)
    return chunk
  }

  private func bytes(at offset: UInt64, count: Int) throws -> [UInt8] {
    guard count >= 0, offset <= size, UInt64(count) <= size - offset else {
      throw ZipArchiveError.malformed
    }
    if count == 0 { return [] }
    try handle.seek(toOffset: offset)
    guard let data = try handle.read(upToCount: count), data.count == count else {
      throw ZipArchiveError.malformed
    }
    return [UInt8](data)
  }
}

extension Array where Element == UInt8 {
  /// Bounds-checked little-endian read; malformed archives throw instead of trapping.
  fileprivate func le<T: FixedWidthInteger & UnsignedInteger>(_ offset: Int, as _: T.Type) throws
    -> T
  {
    let width = T.bitWidth / 8
    guard offset >= 0, offset <= count - width else { throw ZipArchiveError.malformed }
    var value: T = 0
    for index in 0..<width {
      value |= T(self[offset + index]) << (8 * index)
    }
    return value
  }
}
