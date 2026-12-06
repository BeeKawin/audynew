// Only static runtime/model files are fetched. Camera tensors stay inside this worker.
(() => {
  let worker;
  let sequence = 0;
  const pending = new Map();
  function reset() {
    worker?.terminate();
    worker = undefined;
    for (const task of pending.values()) {
      clearTimeout(task.timer);
      task.reject(Error('Local recognition unavailable'));
    }
    pending.clear();
  }
  window.audyRunEmotionModel = (name, data, size) => new Promise((resolve, reject) => {
    if (!worker) {
      worker = new Worker(new URL('emotion_runtime/worker.js', document.baseURI), {type: 'module'});
      worker.onerror = reset;
      worker.onmessage = ({data: {id, result, error}}) => {
        const task = pending.get(id);
        if (!task) return;
        pending.delete(id);
        clearTimeout(task.timer);
        if (error) task.reject(Error(error));
        else task.resolve(result);
      };
    }
    const id = ++sequence;
    pending.set(id, {resolve, reject, timer: setTimeout(reset, 30000)});
    worker.postMessage({id, name, data, size});
  });
})();
