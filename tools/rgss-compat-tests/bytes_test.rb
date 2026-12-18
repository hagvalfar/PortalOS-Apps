require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
orig = $RGSS_SCRIPTS.map { |s| s[3].b.dup }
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
# every changed line
$RGSS_SCRIPTS.each_with_index do |s, i|
  a = orig[i].lines; b = s[3].b.lines
  next if a == b
  a.each_with_index { |l, n| puts format("  %03d:%-5d %s\n           -> %s", i, n + 1, l.strip[0,110], b[n].to_s.strip[0,110]) if b[n] != l && l.include?("[") }
end
# AudioUtilities play time on real game audio
def safeExists?(f); File.exist?(f); end
t = $RGSS_SCRIPTS[50][3].b
a = t.index("# internal function\ndef getOggPage"); z = t.index("# Creates wave data")
eval(t[a...z].force_encoding("UTF-8"), TOPLEVEL_BINDING, "AudioUtilities")
p [:ogg, getPlayTime("/u/audio/t.ogg")]
# synthetic MP3 frame header: FF FB 90 64 = MPEG1 L3 128 kbps 44.1 kHz
File.binwrite("/tmp/t.mp3", ("\xFF\xFB\x90\x64".b + "\x00".b * 413) * 100)
p [:mp3, getPlayTime("/tmp/t.mp3")]
File.binwrite("/tmp/t.wav", ["RIFF", 36 + 176400, "WAVE", "fmt ", 16, 1, 2, 44100, 176400, 4, 16, "data", 176400].pack("a4Va4a4VvvVVvva4V") + "\x00".b * 176400)
p [:wav, getPlayTime("/tmp/t.wav")]
p [:byte_helper, PortalCompat.byte("\xEF\xBB".b, 0), PortalCompat.byte([7, 8], 1), (PortalCompat.byte(nil, 0) rescue :nomethod)]
