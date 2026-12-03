import Foundation
import AVFoundation

/// Instrumental audio for svp -> vfp: 44.1 kHz stereo 16-bit WAV, as svp2vfp.py makes it with ffmpeg.
/// ffmpeg is used when it is installed (same bytes as the Python script); otherwise AVFoundation converts the file.
public enum Audio {
    public static func findFFmpeg() -> String? {
        if ProcessInfo.processInfo.environment["SVPVFP_FFMPEG"] == "none" { return nil }     // to test the fallback
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]
        if let path = ProcessInfo.processInfo.environment["PATH"] { dirs = path.split(separator: ":").map(String.init) + dirs }
        return dirs.map { $0 + "/ffmpeg" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// convert `input` to a 44.1 kHz stereo pcm_s16le WAV at `output`; returns which tool did it
    @discardableResult
    public static func toWav(_ input: String, _ output: String) throws -> String {
        if let ff = findFFmpeg() {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: ff)
            p.arguments = ["-v", "error", "-y", "-i", input, "-ac", "2", "-ar", "44100", "-c:a", "pcm_s16le", output]
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            let msg = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                throw ConverterError("ffmpeg가 반주 파일을 변환하지 못했습니다: " + String(decoding: msg, as: UTF8.self))
            }
            return "ffmpeg"
        }
        try avfoundationToWav(input, output)
        return "AVFoundation"
    }

    static func avfoundationToWav(_ input: String, _ output: String) throws {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: URL(fileURLWithPath: input)) }
        catch { throw ConverterError("반주 파일을 열 수 없습니다: \(input)") }
        let inFmt = file.processingFormat
        let channels = inFmt.channelCount
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: channels, interleaved: false),
              let converter = AVAudioConverter(from: inFmt, to: target)
        else { throw ConverterError("반주 파일 형식을 변환할 수 없습니다") }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue

        var left: [Float] = [], right: [Float] = []
        let chunk: AVAudioFrameCount = 1 << 15
        var finished = false
        var readError: Error?
        while true {
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: chunk) else { break }
            var err: NSError?
            let status = converter.convert(to: outBuf, error: &err) { _, outStatus in
                let left = file.length - file.framePosition          // reading at the end throws, so stop before it
                if finished || left <= 0 { finished = true; outStatus.pointee = .endOfStream; return nil }
                let n = AVAudioFrameCount(min(Int64(chunk), left))
                guard let buf = AVAudioPCMBuffer(pcmFormat: inFmt, frameCapacity: n) else {
                    outStatus.pointee = .endOfStream; return nil
                }
                do { try file.read(into: buf, frameCount: n) } catch { readError = error; finished = true; outStatus.pointee = .endOfStream; return nil }
                if buf.frameLength == 0 { finished = true; outStatus.pointee = .endOfStream; return nil }
                outStatus.pointee = .haveData
                return buf
            }
            if let e = err ?? readError { throw ConverterError("반주 파일 변환 실패: \(e.localizedDescription)") }
            let n = Int(outBuf.frameLength)
            if n > 0, let ch = outBuf.floatChannelData {
                left.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: n))
                right.append(contentsOf: UnsafeBufferPointer(start: ch[channels > 1 ? 1 : 0], count: n))
            }
            if status == .endOfStream || status == .error || (n == 0 && finished) { break }
        }
        var pcm = Data(capacity: left.count * 4)
        // ffmpeg's "-ac 2" spreads a mono source over both channels at -3 dB, in 15-bit fixed point (23170 = 2^15/sqrt 2)
        let mono = channels == 1
        func s16(_ x: Float) -> UInt16 {
            var v = Int(max(-32768, min(32767, (x * 32768).rounded())))
            if mono { v = (v * 23170 + 16384) >> 15 }
            return UInt16(bitPattern: Int16(v))
        }
        for i in 0..<left.count { pcm.le16(s16(left[i])); pcm.le16(s16(right[i])) }
        var wav = Data()
        wav.append(contentsOf: Array("RIFF".utf8)); wav.le32(UInt32(36 + pcm.count)); wav.append(contentsOf: Array("WAVE".utf8))
        wav.append(contentsOf: Array("fmt ".utf8)); wav.le32(16); wav.le16(1); wav.le16(2); wav.le32(44100)
        wav.le32(44100 * 4); wav.le16(4); wav.le16(16)
        wav.append(contentsOf: Array("data".utf8)); wav.le32(UInt32(pcm.count))
        wav += pcm
        try wav.write(to: URL(fileURLWithPath: output))
    }

    /// (frames, sample rate, channels) of a WAV file, as Python's wave module reads them
    public static func wavInfo(_ path: String) throws -> (frames: Int, sampleRate: Int, channels: Int) {
        let d = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        let bad = ConverterError("WAV 파일을 읽을 수 없습니다: \(path)")
        guard d.count >= 12, d.prefix(4) == Data("RIFF".utf8), d.subdata(in: 8..<12) == Data("WAVE".utf8) else { throw bad }
        var p = 12
        var sr = 0, ch = 0, block = 0
        while p + 8 <= d.count {
            let id = String(decoding: d.subdata(in: p..<p + 4), as: UTF8.self)
            let size = ZipReader.u32(d, p + 4)
            if id == "fmt " {
                ch = ZipReader.u16(d, p + 10); sr = ZipReader.u32(d, p + 12)
                let bits = ZipReader.u16(d, p + 22)
                block = ch * ((bits + 7) / 8)
            } else if id == "data" {
                guard block > 0 else { throw bad }
                return (size / block, sr, ch)
            }
            p += 8 + size + (size & 1)
        }
        throw bad
    }
}
