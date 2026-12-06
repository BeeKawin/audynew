import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';

bool _initialized = false;
final _sessions = <String, Future<OrtSession>>{};

Future<OrtSession> _load(String name) async {
  if (!_initialized) {
    OrtEnv.instance.init();
    _initialized = true;
  }
  final asset = await rootBundle.load('assets/ai/$name.onnx');
  final options = OrtSessionOptions();
  try {
    return OrtSession.fromBuffer(
      asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      options,
    );
  } finally {
    options.release();
  }
}

Future<Float32List> runEmotionModel(
  String name,
  Float32List data,
  int size,
) async {
  final pending = _sessions.putIfAbsent(name, () => _load(name));
  late final OrtSession session;
  try {
    session = await pending;
  } catch (_) {
    if (identical(_sessions[name], pending)) _sessions.remove(name);
    rethrow;
  }
  final input = OrtValueTensor.createTensorWithDataList(data, [
    1,
    name == 'expression' ? 1 : 3,
    size,
    size,
  ]);
  final options = OrtRunOptions();
  List<OrtValue?>? outputs;
  try {
    outputs = await session.runAsync(options, {
      session.inputNames.first: input,
    });
    final row = (outputs!.first!.value as List).single as List;
    return Float32List.fromList(row.cast<double>());
  } finally {
    for (final value in outputs ?? <OrtValue?>[]) {
      value?.release();
    }
    input.release();
    options.release();
  }
}

Future<void> discardCapture(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}
