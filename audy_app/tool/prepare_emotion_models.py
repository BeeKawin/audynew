"""Prepare the OpenCV Zoo 2023mar YuNet and ONNX Model Zoo FER+ opset-8 exports.

Pass the original YuNet, FER+, and MobileFaceNet FER files, in order. Specialize the detector to 320 pixels,
pack its box/score heads, and compress FER+ weights for device distribution.
"""
import sys
from pathlib import Path
import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

out = Path(__file__).resolve().parents[1] / "assets" / "ai"
face, expression, aligned = (onnx.load(path) for path in sys.argv[1:])
for dim in face.graph.input[0].type.tensor_type.shape.dim[2:]:
    dim.dim_value = 320
del face.graph.value_info[:]
del face.graph.output[:]
heads = []
for stride in (8, 16, 32):
    name = f"head_{stride}"
    heads.append(name)
    face.graph.node.append(helper.make_node(
        "Concat", [f"{prefix}_{stride}" for prefix in ("cls", "obj", "bbox", "kps")],
        [name], axis=2))
face.graph.node.extend([
    helper.make_node("Concat", heads, ["heads"], axis=1),
    helper.make_node("Flatten", ["heads"], ["faces"], axis=1),
])
face.graph.output.append(helper.make_tensor_value_info("faces", TensorProto.FLOAT, [1, 33600]))
# Store convolution and dense weights as symmetric int8 with one scale per
# output channel. ONNX Runtime folds these constant Cast/Mul nodes at load.
expression.ir_version = 4
frozen = {w.name for w in expression.graph.initializer}
inputs = [i for i in expression.graph.input if i.name not in frozen]
del expression.graph.input[:]
expression.graph.input.extend(inputs)
weight_axes = {n.input[1]: (0 if n.op_type == "Conv" else 1)
               for n in expression.graph.node if n.op_type in ("Conv", "MatMul")}
# FER+ stores its first dense matrix as a four-dimensional constant.
for node in expression.graph.node:
    if node.op_type == "Reshape" and node.output[0] in weight_axes:
        weight = next((v for v in expression.graph.initializer if v.name == node.input[0]), None)
        if weight is not None:
            weight_axes[weight.name] = len(weight.dims) - 1
nodes = []
for w in list(expression.graph.initializer):
    if w.name not in weight_axes:
        continue
    values = numpy_helper.to_array(w)
    axes = tuple(i for i in range(values.ndim) if i != weight_axes[w.name])
    scale = np.maximum(np.max(np.abs(values), axis=axes, keepdims=True) / 127, 1e-12)
    codes = np.clip(np.rint(values / scale), -127, 127).astype(np.int8)
    name = w.name
    expression.graph.initializer.remove(w)
    expression.graph.initializer.extend([numpy_helper.from_array(codes, name+"_codes"),
                                        numpy_helper.from_array(scale, name+"_scale")])
    nodes.extend([helper.make_node("Cast", [name+"_codes"], [name+"_float"], to=TensorProto.FLOAT),
                  helper.make_node("Mul", [name+"_float", name+"_scale"], [name])])
original = list(expression.graph.node)
del expression.graph.node[:]
expression.graph.node.extend(nodes + original)
frozen = {w.name for w in aligned.graph.initializer}
inputs = [i for i in aligned.graph.input if i.name not in frozen]
del aligned.graph.input[:]
aligned.graph.input.extend(inputs)
for name, model in (("face", face), ("expression", expression), ("aligned_expression", aligned)):
    onnx.checker.check_model(model)
    onnx.save(model, out / f"{name}.onnx")
