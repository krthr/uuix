# uuix

A tiny, fast, cryptographically secure UUID (v4) generator for Crystal.

> Crystal port of [@lukeed/uuid](https://github.com/lukeed/uuid)

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     uuix:
       github: krthr/uuix
   ```

2. Run `shards install`

## Usage

```crystal
require "uuix"

# Thread- and fiber-safe convenience API (uses a Mutex-guarded shared pool)
puts UUIX.random # => "bc524cd7-5ec3-48c4-9bcc-e9013c69dd6e"

# Write directly to an IO without allocating a String
UUIX.write(STDOUT)

# Raw 16-byte RFC 9562 / RFC 4122 v4 bytes
bytes = UUIX.random_bytes

# Lock-free instance generator for hot loops or per-fiber/worker use
gen = UUIX::Generator.new
puts gen.random

# Custom pool size (at least 16 bytes) or custom Random source (defaults to Random::Secure)
custom = UUIX::Generator.new(buffer_size: 8192, random: Random::Secure)
puts custom.random

# Format 16 raw bytes into a canonical v4 UUID string
puts UUIX.format(Bytes.new(16, 0_u8)) # => "00000000-0000-4000-8000-000000000000"
```

## Benchmarks

Run with `crystal run --release benchmarks/benchmark.cr`:

```text
Crystal 1.22.3 [3462c0774] (2026-11-13)

LLVM: 15.0.7
Default target: aarch64-apple-macosx11.0

 UUIX::Generator#write  73.99M ( 13.52ns) (± 7.52%)   0.0B/op        fastest
UUIX::Generator#random  41.83M ( 23.91ns) (± 2.24%)  64.0B/op   1.77× slower
           UUIX.random  28.24M ( 35.42ns) (± 9.58%)  64.0B/op   2.62× slower
 UUID.v4 (struct only)   5.71M (175.09ns) (± 5.05%)   0.0B/op  12.95× slower
          UUID.v4.to_s   4.32M (231.44ns) (± 6.23%)   176B/op  17.12× slower
```

## How it works

1. **Compile-time hex-pair lookup table** — 512 bytes of precomputed lowercase hex pairs (`"00"`..`"ff"`), emitting two characters per byte with no runtime table initialization.
2. **Reusable CSPRNG byte pool** — allocates a 4096-byte `Bytes` buffer once and refills it in place via `Random::Secure.random_bytes`, supplying **256** UUIDs per refill.
3. **Direct string construction** — writes all 36 ASCII bytes straight into `String.new(36)` (or directly to an `IO` via `write`), avoiding intermediate arrays and `String::Builder`.

## Contributing

1. Fork it (<https://github.com/krthr/uuix/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [krthr](https://github.com/krthr) - creator and maintainer
