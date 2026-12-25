import Foundation

/// Something OpenCam can do once a part of it is downloaded. This list is the only place an add-on is described: Settings, Add-ons and
/// every button that needs one read it.
///
/// An add-on is data or a program of someone else's, at a fixed address, version and checksum. No outside code is loaded into OpenCam.
/// One with no `files` is in the app already and is only turned on. `needs` says what else it takes, such as a key. One that runs a program marks that file with `runs`.
package struct AddOn: Identifiable, Equatable, Sendable {
    package enum ID: String, CaseIterable, Sendable { case transcripts, clearVoice = "clear-voice", calls = "guest-calls" }

    package struct File: Equatable, Sendable {
        /// Where it goes in the add-on's folder.
        package var path: String
        package var address: URL
        package var version: String
        package var sha256: String
        package var bytes: Int64
        /// The checksum of a program without its signature. Signing an app signs the programs in it again, which changes only that.
        package var code: String?
        /// Where versions before 1.99.31 had it inside the app.
        package var inApp: String?
        /// A program, and what to ask it to see that macOS runs it.
        package var runs: [String]?

        package init(path: String, address: URL, version: String, sha256: String, bytes: Int64, code: String? = nil, inApp: String? = nil, runs: [String]? = nil) {
            (self.path, self.address, self.version, self.sha256, self.bytes, self.code, self.inApp, self.runs) = (path, address, version, sha256, bytes, code, inApp, runs)
        }
    }

    package struct Needs: Equatable, Sendable {
        package var appleChip = false
        package var macOS = 14
        /// The name of the key it needs, for a person to paste. nil: none.
        package var key: String?
    }

    package var id: ID
    package var name: String
    /// What it does, in one plain line.
    package var does: String
    package var maker: String
    /// nil: nothing of someone else's is downloaded.
    package var license: String?
    package var licenseLink: URL?
    package var needs = Needs()
    /// Its folder, in OpenCam's own in Application Support.
    package var folder: String
    package var files: [File]

    /// Its code is in the app, so there is nothing to download.
    package var isInApp: Bool { files.isEmpty }
    package var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    package var size: String { Self.size(bytes) }
    /// As Finder counts, in whole MB.
    package static func size(_ bytes: Int64) -> String {
        bytes < 1_000_000 ? bytes.formatted(.byteCount(style: .file)) : "\(Int((Double(bytes) / 1_000_000).rounded())) MB"
    }

    /// Why this Mac can't use it. nil: it can.
    package var cantWork: String? {
        #if !arch(arm64)
        if needs.appleChip { return "Needs a Mac with an Apple chip." }
        #endif
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < needs.macOS { return "Needs macOS \(needs.macOS) or later." }
        return nil
    }

    // MARK: The list

    package static let all = [transcripts, clearVoice, calls]
    package static func with(_ id: ID) -> AddOn { all.first { $0.id == id }! }

    /// The model is one published version of FluidInference's Core ML build. `Bark.fetch` gets it.
    package static let barkVersion = "73b0c0da665d29ea0332e9f0d32da8e26a4cdb38"

    package static let transcripts = AddOn(
        id: .transcripts, name: "Transcripts", does: "Turns what you said into text on this Mac, ums and repeats included, so you can cut your video by its words. In English.",
        maker: "Underdog Bark 3.0 by Conway Research, built for the Mac by FluidInference", license: "CC BY 4.0",
        licenseLink: URL(string: "https://creativecommons.org/licenses/by/4.0/")!,
        needs: .init(appleChip: true, macOS: 15), folder: "Models/bark-3.0",
        files: [
            ("Encoder.mlmodelc/weights/weight.bin", 398_467_968, "d0c050671b447917966d4c01ef4a5ccef671115735d9b298b6ec965caa681c27"),
            ("Encoder.mlmodelc/model.mil", 1_012_888, "a8030e936a37ef01c76de2cd75e45a94c0100cf45332c5bb16d59cf4842890ee"),
            ("Encoder.mlmodelc/coremldata.bin", 557, "b84bc0a623f0615306c6419592e0702fa023f36783e16ebd77f67b9fc5d9dd0a"),
            ("Encoder.mlmodelc/analytics/coremldata.bin", 243, "03ea5a53546d8685994980f95dba47b2b5d6e80c847515a8b1e8231ab975d233"),
            ("Decoder.mlmodelc/weights/weight.bin", 23_604_992, "e2331b87b4f9db9f0eff71eae05df427a19d47402882d52ca8eadf1c856040cf"),
            ("Decoder.mlmodelc/model.mil", 13110, "34bd2cc0a00dd7a485f0aa90f58d6b516c94ee8f4842de92aad7b581849df289"),
            ("Decoder.mlmodelc/metadata.json", 3427, "46e72efe6cf0ea73d6a0ca108c71bc398080f1534b43e8f490509353124c6e3a"),
            ("Decoder.mlmodelc/coremldata.bin", 563, "28a03db82d95bc2c5a48a6c446942ec43452b45d505a77485e5e02b55c3c46dc"),
            ("Decoder.mlmodelc/analytics/coremldata.bin", 243, "6845726bb7bb79b418c1e0019af13eca816ad7a6e3bd8eace241ae63197712c2"),
            ("JointDecisionv3.mlmodelc/weights/weight.bin", 12_642_764, "aab5aacdd31dc5644ab3f000f38bc8d94e30d50da585ba49165fa5872a53152a"),
            ("JointDecisionv3.mlmodelc/model.mil", 11777, "167357ff6d558349e745047c6e3f610010d047ec21ab6f56df2dbb041f096baa"),
            ("JointDecisionv3.mlmodelc/metadata.json", 3571, "f65d46443115eae860de6334a184cdce83318e126a8961b17d78c33e382b5c72"),
            ("JointDecisionv3.mlmodelc/coremldata.bin", 595, "1e80f5a625d6df5b41d174bf2837b442d51382532bfd32995dbb1919afd9bfa1"),
            ("JointDecisionv3.mlmodelc/analytics/coremldata.bin", 243, "8b527affb76296ea13a810f12cb73c4e6303dca68f3830dd28f8c3d60fe22987"),
            ("Preprocessor.mlmodelc/weights/weight.bin", 491_072, "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea"),
            ("Preprocessor.mlmodelc/model.mil", 28181, "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93"),
            ("Preprocessor.mlmodelc/metadata.json", 2841, "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf"),
            ("Preprocessor.mlmodelc/coremldata.bin", 486, "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d"),
            ("Preprocessor.mlmodelc/analytics/coremldata.bin", 243, "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d"),
            ("parakeet_vocab.json", 151_122, "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
        ].map { path, bytes, sum in
            File(path: path, address: URL(string: "https://huggingface.co/FluidInference/bark-3.0-coreml/resolve/\(barkVersion)/bark-3.0/\(path)")!, version: barkVersion, sha256: sum, bytes: bytes)
        })

    /// The same release and checksums as `scripts/get-deep-filter.sh`.
    package static let clearVoice = AddOn(
        id: .clearVoice, name: "Clear voice", does: "Takes the noise out from under your words, not only between them. It runs on this Mac.",
        maker: "DeepFilterNet by Hendrik Schr\u{F6}ter", license: "MIT or Apache 2.0",
        licenseLink: URL(string: "https://github.com/Rikorose/DeepFilterNet/blob/v0.5.6/LICENSE")!,
        folder: "Add-ons/clear-voice", files: [deepFilter, .init(
            path: "LICENSE-MIT", address: URL(string: "https://raw.githubusercontent.com/Rikorose/DeepFilterNet/v0.5.6/LICENSE-MIT")!, version: "0.5.6",
            sha256: "24e6bb09c928af8d8e56268082f87413247ce36b39dd5d33add2f9893968065e", bytes: 1083, inApp: "Contents/Resources/Licenses/DeepFilterNet-LICENSE-MIT")])

    /// The call's code is in the app. Whether it is on is a setting: see `AddOnStore`.
    package static let calls = AddOn(
        id: .calls, name: "Guest calls", does: "Invite a guest to the Studio with a link. Each of you is recorded on your own computer.",
        maker: "A call uses your own LiveKit account, which is free to start. You set it up once, in Settings, Calls.",
        needs: .init(key: "LiveKit"), folder: "Add-ons/guest-calls", files: [])

    package static let deepFilterPath = "deep-filter"

    private static var deepFilter: File {
        #if arch(arm64)
        let chip = "aarch64", sum = "4601e7f4e4c03e59a4c5b5000216ef3add3e808799cfccd95e14e83ea4611081", bytes: Int64 = 27_877_081
        let code: String? = "7f762ebbfd84caa8a54b439e325ca123ff1af9f7ecc37f170b3d3eb736505897"
        #else
        let chip = "x86_64", sum = "d3be84003acb7c23e738ad7f70a158ec779a8d233a82e7fa3e717d112eb5b50f", bytes: Int64 = 29_933_512
        let code: String? = nil
        #endif
        return .init(path: deepFilterPath, address: URL(string: "https://github.com/Rikorose/DeepFilterNet/releases/download/v0.5.6/deep-filter-0.5.6-\(chip)-apple-darwin")!,
                     version: "0.5.6", sha256: sum, bytes: bytes, code: code, inApp: "Contents/MacOS/deep-filter", runs: ["--version"])
    }
}
