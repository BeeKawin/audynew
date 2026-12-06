import 'dart:js_interop';
import 'dart:typed_data';

@JS('audyRunEmotionModel')
external JSPromise<JSFloat32Array> _run(
  JSString name,
  JSFloat32Array data,
  JSNumber size,
);

@JS('URL.revokeObjectURL')
external void _revoke(JSString url);

Future<Float32List> runEmotionModel(
  String name,
  Float32List data,
  int size,
) async => (await _run(name.toJS, data.toJS, size.toJS).toDart).toDart;

Future<void> discardCapture(String path) async {
  if (path.startsWith('blob:')) _revoke(path.toJS);
}
