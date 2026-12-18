# Map view 0 (mkxp-z Tilemap) with Uranium's scripts: the SynchronizedTilemap
# fix passes static autotiles (paths) to the Tilemap, then MAPVIEWMODE 1 -> 0.
# Runs the patched sync method against a stub Tilemap autotile array.
require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
ok = true
check = lambda { |name, cond| puts "#{name.ljust(58)} #{cond ? 'OK' : 'FAIL'}"; ok &&= cond }
settings = $RGSS_SCRIPTS.find { |s| s[3].b =~ /^\s*MAPVIEWMODE\s*=/n }
check.("MAPVIEWMODE = 0", settings[3].b =~ /^\s*MAPVIEWMODE\s*=\s*0\b/n)
xp = $RGSS_SCRIPTS.find { |s| s[3].b.include?("class SynchronizedTilemapAutotilesInternal") }
src = xp[3].b
a = src.index("class SynchronizedTilemapAutotilesInternal"); b = src.index(/class SynchronizedTilemapAutotiles\s*$/n, a + 10)
class Bitmap # stand-in: size only
  attr_reader :width, :height
  def initialize(w, h) = (@width, @height = w, h)
  def blt(*) = nil
  def dispose = nil
  def disposed? = false
end
class Rect; def initialize(*) = nil; end
module Graphics; def self.frame_count = 0; end
eval(src[a...b], TOPLEVEL_BINDING, "SynchronizedTilemapAutotilesInternal")
native = []
at = SynchronizedTilemapAutotilesInternal.new(native)
at[3] = Bitmap.new(96, 128)  # path: one frame
at[0] = Bitmap.new(1824, 128) # pond: 19 frames
at[4] = Bitmap.new(128, 32)   # flower: 4 frames
check.("static autotile reaches the Tilemap", native[3] && native[3].width == 96)
check.("animated autotile: one 96x128 frame", native[0] && native[0].width == 96)
check.("small animated autotile: one 32x32 frame", native[4] && native[4].width == 32)
check.("unset autotile stays nil (Tilemap refuses nil)", native[1].nil?)
puts(ok ? "mapview: all OK" : "mapview: FAIL")
