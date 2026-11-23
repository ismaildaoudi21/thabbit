"""Generate a tiny raw-INT64-attribute fixture for ORT's ARM32 CSE alignment bug.

Requires onnx/numpy. Run the native probe in legacy/fixed modes on Android
ARMv7; see docs/ANDROID_SIGBUS_0_1_9.md. This does not change the app model.
"""
from pathlib import Path

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

value = numpy_helper.from_array(np.array([1], dtype=np.int64))
graph = helper.make_graph(
    [
        helper.make_node('Shape', ['x'], ['shape']),
        helper.make_node('ConstantOfShape', ['shape'], ['a'], value=value),
        helper.make_node('ConstantOfShape', ['shape'], ['b'], value=value),
        helper.make_node('Add', ['a', 'b'], ['y']),
    ],
    'arm32_cse_raw_int64',
    [helper.make_tensor_value_info('x', TensorProto.FLOAT, [1, 'samples'])],
    [helper.make_tensor_value_info('y', TensorProto.INT64, [1, 'samples'])],
)
model = helper.make_model(graph, opset_imports=[helper.make_opsetid('', 17)], ir_version=8)
onnx.checker.check_model(model)
target = Path('build/crash11/native/cse-repro.onnx')
target.parent.mkdir(parents=True, exist_ok=True)
onnx.save(model, target)
print(target, target.stat().st_size)
