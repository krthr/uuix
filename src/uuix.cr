require "random/secure"

# A tiny, fast, cryptographically secure UUID v4 generator for Crystal.
#
# Performance comes from:
# 1. A compile-time 512-byte lowercase hexadecimal byte-pair lookup table.
# 2. A reusable random byte pool (`BUFFER_SIZE = 4096` bytes by default,
#    supplying 256 UUIDs per `Random::Secure` refill) refilled in place.
# 3. Direct 36-byte `String.new(36)` construction with no intermediate arrays
#    or `String::Builder` overhead.
module UUIX
  VERSION = {{ `shards version #{__DIR__}`.chomp.stringify }}

  # Default random pool size in bytes (4096 bytes = 256 UUIDs per refill).
  BUFFER_SIZE = 4096

  # Canonical hyphenated UUID string length in bytes.
  UUID_LEN = 36

  # Compile-time lookup table of 256 lowercase hex pairs (`"00"`..`"ff"`).
  private HEX = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f" \
                "202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f" \
                "404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f" \
                "606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f" \
                "808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f" \
                "a0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbebf" \
                "c0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedf" \
                "e0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff".to_slice

  # Buffered cryptographic UUID v4 generator.
  #
  # Not synchronized internally; create one instance per fiber/worker for
  # lock-free throughput, or use the module-level `UUIX.random` methods which
  # guard a shared generator with a `Mutex`.
  class Generator
    # Configured refill size in bytes.
    getter buffer_size : Int32

    def initialize(@buffer_size : Int32 = BUFFER_SIZE, @random : Random = Random::Secure)
      raise ArgumentError.new("buffer_size must be at least 16 bytes") if @buffer_size < 16
      @buffer = Bytes.new(@buffer_size)
      @idx = @buffer_size
    end

    # Number of unused random bytes currently buffered.
    def remaining : Int32
      @buffer_size - @idx
    end

    # Generates a canonical 36-character lowercase UUID v4 string.
    def random : String
      src = next_chunk_ptr
      String.new(UUID_LEN) do |dst|
        UUIX.format_ptr(src, dst)
        {UUID_LEN, UUID_LEN}
      end
    end

    # Writes a canonical 36-byte lowercase UUID v4 directly to `io` without
    # allocating a `String`.
    def write(io : IO) : Nil
      buf = uninitialized StaticArray(UInt8, 36)
      UUIX.format_ptr(next_chunk_ptr, buf.to_unsafe)
      io.write(buf.to_slice)
    end

    # Generates 16 random bytes with RFC 9562 / RFC 4122 version 4 and variant 1 bits set.
    def random_bytes : StaticArray(UInt8, 16)
      src = next_chunk_ptr
      buf = uninitialized StaticArray(UInt8, 16)
      buf.to_unsafe.copy_from(src, 16)
      buf.to_unsafe[6] = (buf.to_unsafe[6] & 0x0f_u8) | 0x40_u8
      buf.to_unsafe[8] = (buf.to_unsafe[8] & 0x3f_u8) | 0x80_u8
      buf
    end

    @[AlwaysInline]
    private def next_chunk_ptr : Pointer(UInt8)
      if @idx > @buffer_size - 16
        refill
      end
      ptr = @buffer.to_unsafe + @idx
      @idx += 16
      ptr
    end

    @[NoInline]
    private def refill : Nil
      @random.random_bytes(@buffer)
      @idx = 0
    end
  end

  @@mutex = Mutex.new
  @@default = Generator.new

  # Generates a canonical 36-character lowercase UUID v4 string using a
  # thread- and fiber-safe shared `Generator`.
  def self.random : String
    raw = random_bytes
    String.new(UUID_LEN) do |dst|
      format_ptr(raw.to_unsafe, dst)
      {UUID_LEN, UUID_LEN}
    end
  end

  # Generates 16 UUID v4 bytes with RFC 9562 / RFC 4122 version 4 and variant 1 bits set.
  def self.random_bytes : StaticArray(UInt8, 16)
    @@mutex.synchronize { @@default.random_bytes }
  end

  # Writes a canonical 36-byte lowercase UUID v4 directly to `io` without
  # allocating a `String`.
  def self.write(io : IO) : Nil
    raw = random_bytes
    buf = uninitialized StaticArray(UInt8, 36)
    format_ptr(raw.to_unsafe, buf.to_unsafe)
    io.write(buf.to_slice)
  end

  # Formats 16 bytes as a canonical 36-character lowercase UUID v4 string,
  # applying RFC 9562 / RFC 4122 version 4 and variant 1 bit masks.
  def self.format(bytes : Bytes) : String
    raise ArgumentError.new("bytes must be at least 16 bytes") if bytes.size < 16
    String.new(UUID_LEN) do |dst|
      format_ptr(bytes.to_unsafe, dst)
      {UUID_LEN, UUID_LEN}
    end
  end

  # Formats 16 bytes into `dst` (must be at least 36 bytes), applying
  # RFC 9562 / RFC 4122 version 4 and variant 1 bit masks.
  def self.format_to(bytes : Bytes, dst : Bytes) : Nil
    raise ArgumentError.new("bytes must be at least 16 bytes") if bytes.size < 16
    raise ArgumentError.new("dst must be at least 36 bytes") if dst.size < UUID_LEN
    format_ptr(bytes.to_unsafe, dst.to_unsafe)
  end

  @[AlwaysInline]
  private def self.put_hex(dst : Pointer(UInt8), pos : Int32, byte : UInt8) : Nil
    idx = byte.to_i32 << 1
    hex = HEX.to_unsafe
    dst[pos] = hex[idx]
    dst[pos + 1] = hex[idx + 1]
  end

  # :nodoc:
  @[AlwaysInline]
  protected def self.format_ptr(src : Pointer(UInt8), dst : Pointer(UInt8)) : Nil
    put_hex(dst, 0, src[0])
    put_hex(dst, 2, src[1])
    put_hex(dst, 4, src[2])
    put_hex(dst, 6, src[3])
    dst[8] = '-'.ord.to_u8
    put_hex(dst, 9, src[4])
    put_hex(dst, 11, src[5])
    dst[13] = '-'.ord.to_u8
    put_hex(dst, 14, (src[6] & 0x0f_u8) | 0x40_u8)
    put_hex(dst, 16, src[7])
    dst[18] = '-'.ord.to_u8
    put_hex(dst, 19, (src[8] & 0x3f_u8) | 0x80_u8)
    put_hex(dst, 21, src[9])
    dst[23] = '-'.ord.to_u8
    put_hex(dst, 24, src[10])
    put_hex(dst, 26, src[11])
    put_hex(dst, 28, src[12])
    put_hex(dst, 30, src[13])
    put_hex(dst, 32, src[14])
    put_hex(dst, 34, src[15])
  end
end
