import * as ort from './ort.wasm.min.mjs';

ort.env.wasm.numThreads = 1;
ort.env.wasm.wasmPaths = new URL('./', import.meta.url).href;
const sessions = new Map();

self.onmessage = async ({data: {id, name, data, size}}) => {
  try {
    if (!['face', 'expression','aligned_expression'].includes(name)) throw Error('Unknown model');
    if (!sessions.has(name)) {
      const url = new URL('../assets/assets/ai/' + name + '.onnx', import.meta.url);
      sessions.set(name, ort.InferenceSession.create(url.href, {executionProviders: ['wasm']})
        .catch(error => { sessions.delete(name); throw error; }));
    }
    const session = await sessions.get(name);
    const feeds = {[session.inputNames[0]]: new ort.Tensor('float32', data, [1, name === 'expression' ? 1 : 3, size, size])};
    const outputs = await session.run(feeds);
    const result = outputs[session.outputNames[0]].data;
    self.postMessage({id, result}, [result.buffer]);
  } catch (error) {
    self.postMessage({id, error: String(error)});
  }
};
