require "uuid"
require "./spec_helper"

private UUID_V4_REGEX = /\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/

private class CountingRandom
  include Random

  getter refills : Int32

  def initialize
    @refills = 0
  end

  def next_u : UInt32
    0_u32
  end

  def random_bytes(buf : Bytes) : Nil
    call = @refills
    @refills += 1
    buf.each_index do |i|
      buf[i] = ((call * 73 + i) & 0xff).to_u8
    end
  end
end

private def assert_valid_v4(id : String)
  id.bytesize.should eq(36)
  id.should match(UUID_V4_REGEX)

  parsed = UUID.new(id)
  parsed.version.should eq(UUID::Version::V4)
  parsed.variant.should eq(UUID::Variant::RFC4122)
  parsed.to_s.should eq(id)
end

describe UUIX do
  describe ".random" do
    it "returns a 36-character valid UUID v4 string" do
      id = UUIX.random
      id.should be_a(String)
      assert_valid_v4(id)
    end

    it "produces unique UUIDs across buffer refills" do
      seen = Set(String).new(512)
      512.times do
        id = UUIX.random
        assert_valid_v4(id)
        seen.add?(id).should be_true
      end
      seen.size.should eq(512)
    end

    it "is safe under concurrent fibers" do
      fibers = 8
      per_fiber = 128
      channel = Channel(Array(String)).new(fibers)

      fibers.times do
        spawn do
          ids = Array(String).new(per_fiber) { UUIX.random }
          channel.send(ids)
        end
      end

      seen = Set(String).new(fibers * per_fiber)
      fibers.times do
        channel.receive.each do |id|
          assert_valid_v4(id)
          seen.add?(id).should be_true
        end
      end
      seen.size.should eq(fibers * per_fiber)
    end
  end

  describe ".random_bytes" do
    it "sets RFC 9562 / RFC 4122 version 4 and variant 1 bits" do
      32.times do
        raw = UUIX.random_bytes
        (raw[6] & 0xf0_u8).should eq(0x40_u8)
        (raw[8] & 0xc0_u8).should eq(0x80_u8)
      end
    end
  end

  describe ".write" do
    it "writes a valid 36-byte UUID v4 directly to an IO" do
      io = IO::Memory.new(36)
      UUIX.write(io)
      assert_valid_v4(io.to_s)
    end
  end

  describe ".format and .format_to" do
    it "formats all-zero, all-ff, and sequential byte vectors" do
      UUIX.format(Bytes.new(16, 0_u8)).should eq("00000000-0000-4000-8000-000000000000")
      UUIX.format(Bytes.new(16, 0xff_u8)).should eq("ffffffff-ffff-4fff-bfff-ffffffffffff")

      seq = Bytes.new(16) { |i| i.to_u8 }
      UUIX.format(seq).should eq("00010203-0405-4607-8809-0a0b0c0d0e0f")
    end

    it "enforces version 4 and variant 1 for all 256 values of byte 6 and byte 8" do
      raw = Bytes.new(16, 0_u8)
      256.times do |v|
        raw[6] = v.to_u8
        raw[8] = v.to_u8
        assert_valid_v4(UUIX.format(raw))
      end
    end

    it "writes exact 36 ASCII bytes via format_to" do
      raw = Bytes[0xbc, 0x52, 0x4c, 0xd7, 0x5e, 0xc3, 0x08, 0xc4, 0x1b, 0xcc, 0xe9, 0x01, 0x3c, 0x69, 0xdd, 0x6e]
      dst = Bytes.new(36)
      UUIX.format_to(raw, dst)
      String.new(dst).should eq("bc524cd7-5ec3-48c4-9bcc-e9013c69dd6e")
    end

    it "rejects undersized buffers" do
      expect_raises(ArgumentError) { UUIX.format(Bytes.new(15)) }
      expect_raises(ArgumentError) { UUIX.format_to(Bytes.new(15), Bytes.new(36)) }
      expect_raises(ArgumentError) { UUIX.format_to(Bytes.new(16), Bytes.new(35)) }
    end
  end

  describe UUIX::Generator do
    it "refills once per 256 UUIDs with the default 4096-byte buffer" do
      rng = CountingRandom.new
      gen = UUIX::Generator.new(random: rng)
      gen.buffer_size.should eq(UUIX::BUFFER_SIZE)
      gen.remaining.should eq(0)
      rng.refills.should eq(0)

      256.times do
        assert_valid_v4(gen.random)
      end
      rng.refills.should eq(1)
      gen.remaining.should eq(0)

      assert_valid_v4(gen.random)
      rng.refills.should eq(2)
      gen.remaining.should eq(UUIX::BUFFER_SIZE - 16)
    end

    it "handles non-multiple-of-16 buffer sizes without reading past the end" do
      rng = CountingRandom.new
      gen = UUIX::Generator.new(buffer_size: 24, random: rng)

      assert_valid_v4(gen.random)
      rng.refills.should eq(1)
      gen.remaining.should eq(8)

      assert_valid_v4(gen.random)
      rng.refills.should eq(2)
      gen.remaining.should eq(8)
    end

    it "rejects buffer sizes smaller than 16 bytes" do
      expect_raises(ArgumentError) { UUIX::Generator.new(buffer_size: 15) }
    end

    it "writes directly to IO" do
      gen = UUIX::Generator.new
      io = IO::Memory.new(36)
      gen.write(io)
      assert_valid_v4(io.to_s)
    end
  end
end
