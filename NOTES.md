# Spinel constraints for spinel-telemetry

spinel-telemetry is written for [Spinel](https://github.com/matz/spinel),
an ahead-of-time Ruby compiler, and its tests are run under the fork
(saeki-mototsune/spinel) and under upstream (matz/spinel) in CI. Spinel
compiles every method of every file a program requires and infers one type
for each variable, ivar and method; several shapes that are ordinary Ruby
compile wrongly, or not at all. The code is written around the rules below.

The library was written inside cybertrain, a web framework for Spinel, and
the rules keep the numbers of cybertrain's `spikes/NOTES.md`, where each
was found and where its reduced program and its status on each Spinel build
are kept. A comment in the code cites a rule as "NOTES.md rule N".

## Rules

9. **Seed an empty container with its element type.** An empty Array or
   Hash is built as `Array.new(0) { "" }` (or `{ "" => "" }` then emptied),
   so its element type is known. The tests' events are built so.

34. **One method name, one return type.** Two methods sharing a name on
    unrelated classes whose return types differ can corrupt inference in a
    program that compiles both. The library's names are distinctive
    (`quote_text`, `post_envelope`, `send_error`, `send_logs`,
    `send_transaction`, the `dsn_`, `client_`, `attribute_`, `log_`,
    `span_`, `transaction_` and `profile_` readers), and its ErrorEvent's `error_` readers answer the types a
    program's own error event of the same names is expected to answer
    (cybertrain's does).

58. **A String made in the argument of `.new` is bound to a local first.**
    The generated `new` allocates the object, which may collect, before it
    roots its arguments, so a fresh String only the argument holds can be
    freed. `Dsn.from_text` binds each part to a local before `Dsn.new`.

62. **Read a String parameter through a new `to_s` local before byte
    methods.** A method defined in Ruby source under a builtin's name
    (`getbyte`, `read`, `write`, `<<`) makes every call of that name on a
    *boxed* receiver a switch over the classes that define it, with no
    fallback to the builtin. Spinel's openssl package defines `getbyte`,
    and a program that sends over TLS requires it, so `s.getbyte(i)` on a
    boxed String would raise NoMethodError. Every method that scans a
    String byte by byte starts with `s = text.to_s`.

107. **A backtrace depends on the build.** A release build answers an empty
     `Exception#backtrace`, a `--debug` build one `file:line:in 'meth'`
     frame per Ruby method. An event without a backtrace has no
     `stacktrace`; the frame reader takes both quote styles.

110. **No statement `case` on a plain Integer.** One could compile with an
     undeclared temporary, depending on the whole program. Byte tests are
     `if` / `elsif` chains (`Json.escape_byte`).

126. **A call that answers nil is a statement, its result asserted after
     (never an argument).** Under upstream 2026.10.25 a call of a method
     that always answers nil, written as an argument, compiled to `NULL`.
     Fixed in matz/spinel after that tag (matz/spinel#10260).
