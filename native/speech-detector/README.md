# Speech detector runtime

Subtitle sync measures where people talk with Silero VAD (MIT licence,
`flutter_client/assets/speech/silero_vad_16k.ort`: only its 16 kHz network,
in ONNX Runtime's own format), run by Microsoft's ONNX Runtime (MIT
licence) through its C API from Dart (`lib/services/speech_detector.dart`).

The full runtime is 36 MB for one Android ABI, so it is built here with only
what the model uses (`required_operators_and_types.config`, made by
`python -m onnxruntime.tools.convert_onnx_models_to_ort silero_vad_16k.onnx
--optimization_style Fixed --enable_type_reduction`, ONNX Runtime 1.32.0):
a minimal build, exceptions kept (an error is reported, never a crash).

`.github/workflows/speech-detector-runtime.yml` builds it for Android
(arm64-v8a, armeabi-v7a), Windows x64 and iPhone/iPad (a dynamic
framework) whenever a file here changes; the results are copied by hand to

- `flutter_client/android/app/src/main/jniLibs/<abi>/libonnxruntime.so`
- `flutter_client/windows/onnxruntime/onnxruntime.dll`
- `flutter_client/ios/PopcornOnnxRuntime/onnxruntime.xcframework`

Rebuild it (same ONNX Runtime version) if the model changes.
