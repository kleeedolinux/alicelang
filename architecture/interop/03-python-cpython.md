# Python interoperability through CPython

`Interop.Python` embeds a selected CPython runtime and imports Python modules on demand.

```alice
use Interop.Python

py = Python.runtime(version: "3.12")?
numpy = py.import("numpy")?
values = numpy.arange(10)?
```

Python objects are opaque owned references. The bridge performs `INCREF`/`DECREF` according to handle ownership and holds the GIL for every CPython operation. Python-facing calls run on a managed interpreter-affine worker unless the runtime has safely acquired the GIL on the current thread. Python exceptions become `Result[T, PythonError]` with type, message, and formatted traceback.

Conversions are deliberately visible: `to_alice_copy`, `to_python_copy`, and, for compatible contiguous numeric buffers, `view`. A view retains both owners and is immutable unless both runtimes explicitly agree on exclusive mutable access. Alice values are not automatically exposed as arbitrary Python extension objects in v1.

The bridge supports the CPython C API and its extension ecosystem, not all Python implementations. Virtual-environment selection, initialization, imports, finalization, and package installation are application configuration—not compiler side effects.
