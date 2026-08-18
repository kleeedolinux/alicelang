# Java interoperability through JNI

`Interop.Java` embeds one JVM per Alice process via JNI. It provides Java class imports, constructors, methods, fields, arrays, exceptions, and opaque Java-object handles.

```alice
use Interop.Java

java = Java.vm(classpath: ["libs/tools.jar"], options: ["-Xmx512m"])?
ArrayList = java.import("java.util.ArrayList")?
items = ArrayList.new()?
items.add("Alice")?
```

## Lifecycle and threading

Classpath and JVM options are collected before `Java.vm` initializes the VM; after initialization they are immutable. JNI local references are scoped to each call frame, long-lived references are global references released when their Alice handle drops, and weak global references map to explicit weak handles. Alice workers attach/detach to the JVM through a runtime guard. A JNI handle may not be used after VM shutdown.

JNI exceptions are cleared at the boundary and converted to `Result[T, JavaError]`, preserving class name, message, and Java stack trace. Only declared conversions are automatic: primitives, strings, byte buffers, arrays, and typed handles. Other values are wrapped rather than implicitly copied.

## Limits

There is no implicit Java classpath scan, reflection-derived static Alice type, or second JVM. Java method overload resolution is handled by bridge metadata and explicit signatures when ambiguous. The bridge starts after `Interop.C` because JNI is itself a C ABI consumer.
