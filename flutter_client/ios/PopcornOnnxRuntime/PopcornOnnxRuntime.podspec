# The speech detector's runtime: Microsoft's ONNX Runtime 1.32.0 (MIT
# licence), trimmed to what the detector uses and built as a dynamic
# framework (native/speech-detector). Nothing calls it from Swift: the app
# loads it from Dart (lib/services/speech_detector.dart).
Pod::Spec.new do |s|
  s.name                = 'PopcornOnnxRuntime'
  s.version             = '1.32.0'
  s.summary             = "ONNX Runtime with only the speech detector's operators."
  s.homepage            = 'https://github.com/microsoft/onnxruntime'
  s.license             = { :type => 'MIT' }
  s.author              = 'Microsoft'
  s.source              = { :path => '.' }
  s.platform            = :ios, '15.0'
  s.vendored_frameworks = 'onnxruntime.xcframework'
end
