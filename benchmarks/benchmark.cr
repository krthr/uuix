require "benchmark"
require "uuid"
require "../src/uuix"

puts Crystal::DESCRIPTION
puts

gen = UUIX::Generator.new
io = IO::Memory.new(36)

Benchmark.ips do |x|
  x.report("UUIX::Generator#random") do
    gen.random
  end

  x.report("UUIX::Generator#write") do
    io.clear
    gen.write(io)
  end

  x.report("UUIX.random") do
    UUIX.random
  end

  x.report("UUID.v4.to_s") do
    UUID.v4.to_s
  end

  x.report("UUID.v4 (struct only)") do
    UUID.v4
  end
end
