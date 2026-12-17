require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
bad = 0
$RGSS_SCRIPTS.each_with_index do |s, i|
  begin
    RubyVM::InstructionSequence.compile(s[3].dup.force_encoding("UTF-8"), "#{i}")
  rescue SyntaxError => e
    bad += 1; puts "SYNTAX #{i}: #{e.message[0, 200]}"
  end
end
puts "compile errors: #{bad}"
puts "TEMP lines:"; [32, 50, 98].each { |i| $RGSS_SCRIPTS[i][3].b.lines.each { |l| puts "  #{i}: #{l.strip}" if l =~ /ENV\["TEMP"\]/ } }
class Bitmap
  def initialize(*a); @w, @h = a.size == 2 ? a : [64, 64]; raise "nofile" if a.size == 1 && a[0] == ""; end
  def width; @w; end; def height; @h; end; def disposed?; false; end; def dispose; end
end
def _INTL(*a); a[0]; end
eval($RGSS_SCRIPTS[52][3].dup.force_encoding("UTF-8"), TOPLEVEL_BINDING, "BitmapCache")
b = BitmapCache.load_bitmap("Graphics/Windowskins/skin1")
puts "load_bitmap -> #{b.class} #{b.width}x#{b.height}"
b2 = BitmapCache.load_bitmap("Graphics/Windowskins/skin1")
puts "cached again -> #{b2.equal?(b)}"
p [1, nil, 2].nitems
