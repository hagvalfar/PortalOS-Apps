require 'zlib'
scripts = Marshal.load(File.binread(ARGV[0]))
src = Zlib::Inflate.inflate(scripts[ARGV[1].to_i][2]).b
lines = src.lines
a, b = ARGV[2].to_i, ARGV[3].to_i
(a..b).each { |n| puts format('%4d %s', n, lines[n - 1].to_s.rstrip[0, 220]) }
