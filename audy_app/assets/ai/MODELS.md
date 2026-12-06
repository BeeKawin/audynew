# Emotion Game models

The student game loads YuNet to locate one face, then crops that face for FER+. All inputs, including the optional second reading, stay in device memory. Only the four supported expressions can earn a match. An excluded winner or a weak reading produces the uncertain result.

FER+ uses its original eight-class softmax. A supported winner at 0.75 or above is accepted. A supported winner between 0.50 and 0.75 needs agreement with a second on-device classifier at 0.98 or above. The second classifier uses a 112-pixel RGB image aligned to five facial landmarks. Confidence is the winning model score, not a calibrated estimate of the child's emotion.

| Bundled file | Source export and license | Original SHA-256 |
|---|---|---|
| face.onnx | [OpenCV Zoo YuNet, March 2023](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), MIT | 8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4 |
| expression.onnx | [ONNX Model Zoo FER+, opset 8](https://github.com/onnx/models/tree/main/validated/vision/body_analysis/emotion_ferplus), MIT | a2a2ba6a335a3b29c21acb6272f962bd3d47f84952aaffa03b60986e04efa61c |
| aligned_expression.onnx | [OpenCV Zoo MobileFaceNet FER, July 2022](https://github.com/opencv/opencv_zoo/tree/main/models/facial_expression_recognition), Apache 2.0 | 4f61307602fc089ce20488a31d4e4614e3c9753a7d6c41578c854858b183e1a9 |

The checked-in licenses accompany the weights. Run `python tool/prepare_emotion_models.py <original-yunet> <original-ferplus> <original-mobilefacenet>` from the Flutter project with Python, NumPy and ONNX installed to reproduce the mobile and web model assets. The earlier 96-pixel model is excluded from the Flutter asset manifest.

The browser worker loads the WASM distribution of [onnxruntime-web 1.20.1](https://www.npmjs.com/package/onnxruntime-web/v/1.20.1) from the app's origin. The vendored files, license and third-party notices are in `web/emotion_runtime`. Load and test the runtime JS, MJS and WASM files as one version.
