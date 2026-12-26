// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIMeeting",
    platforms: [.macOS("14.4")],
    targets: [
        // C header of sherpa-onnx, which runs the speech model. scripts/setup.sh downloads the static libraries to vendor/.
        .target(name: "CSherpaOnnx"),
        .target(name: "MeetingCore", dependencies: ["CSherpaOnnx"], linkerSettings: [
            .unsafeFlags(["-L\(Context.packageDirectory)/vendor/sherpa-onnx"]),
        ] + ["sherpa-onnx-c-api", "sherpa-onnx-core", "kaldi-decoder-core", "kaldi-hmm-gmm-core", "kaldi-native-io-core",
             "sherpa-onnx-kaldifst-core", "sherpa-onnx-fstfar", "sherpa-onnx-fstlookahead", "sherpa-onnx-fstngram",
             "sherpa-onnx-fst", "kaldi-native-fbank-core", "kissfft-float", "ssentencepiece_core", "utf8proc", "onnxruntime", "c++",
            ].map { .linkedLibrary($0) } + [.linkedFramework("Foundation"), .linkedFramework("CoreML")]),
        .executableTarget(name: "AIMeeting", dependencies: ["MeetingCore"]),
        // Runs the whole pipeline on an audio file or a tapped process, without the UI.
        .executableTarget(name: "aimeeting-sim", dependencies: ["MeetingCore"]),
        // Plain executable because XCTest is not part of the Command Line Tools.
        .executableTarget(name: "core-tests", dependencies: ["MeetingCore"]),
    ]
)
