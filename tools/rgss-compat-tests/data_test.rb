require "zlib"
module System; def self.is_windows?; false; end; def self.puts(s); Kernel.puts(s); end; end
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
eval($RGSS_SCRIPTS[45][3].dup.force_encoding("UTF-8"), TOPLEVEL_BINDING, "File_Mixins")
t = $RGSS_SCRIPTS[54][3].b
a = t.index("class StringInput #JV"); b = t.index("\nend", t.index("alias sysread read", a)) + 4
eval((t[a...b] + PortalCompat::STRINGINPUT_GETC).force_encoding("UTF-8"), TOPLEVEL_BINDING)
puts "patched 54: #{$RGSS_SCRIPTS[54][3].b.include?("PortalOS: Ruby 1.8 getc")}"
eval(t[t.index("module ::Marshal")...t.index("# Used to determine whether")].force_encoding("UTF-8"), TOPLEVEL_BINDING)
dex = StringInput.new(File.binread("/u/data/dexdata.dat"))
# Essentials pbDexDataOffset: species 1 (index 0), field 19 = happiness; growth rate at 20
dex.pos = 76 * 1 + 19 rescue nil
off = dex.getOffset(1) rescue (puts "getOffset: #{$!.class} #{$!.message}")
p [:offset_class, off.class, off]
dex.pos = 0; b0 = dex.fgetb; w = (dex.pos = 0; dex.fgetdw)
p [:fgetb, b0.class, b0, :fgetdw, w]
eval($RGSS_SCRIPTS[46][3].dup.force_encoding("UTF-8"), TOPLEVEL_BINDING, "Intl") rescue (puts "intl eval: #{$!.message[0,100]}")
msgs = nil
StringInput.open(File.binread("/u/data/messages.dat")) { |f| msgs = Marshal.load(f) }
p [:messages, msgs.class, msgs.is_a?(Array) ? msgs.size : nil]
p [:sample, msgs[0].class, (msgs.find{|m| m.is_a?(Array) && m.compact.size>0} || [])[0..3].compact.first(3)] if msgs.is_a?(Array)
