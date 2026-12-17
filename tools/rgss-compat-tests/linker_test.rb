require "zlib"
$pad = {}; $live = {}
module System; def self.is_windows?; false; end; def self.puts(s); Kernel.puts(s); end; end
module Input
  MOUSELEFT=38; MOUSERIGHT=40; MOUSEMIDDLE=39
  def self.update; end; def self.press?(b); false; end
  def self.raw_key_states; Array.new(512, false); end
end
module Graphics; def self.update; end; end
module Audio
  def self.bgm_play(f, v=100, p=100); puts "RGSS bgm_play #{f} vol=#{v}"; end
  %w(bgm_fade bgm_stop bgs_play bgs_fade bgs_stop me_play me_fade me_stop se_play se_stop).each { |m| define_singleton_method(m) { |*a| } }
end
class Win32API
  def initialize(dll, func, *a); raise "no native"; end
  def call(*a); 0; end
end
load "/u/tools/win32_wrap.rb"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
src = lambda { |i| $RGSS_SCRIPTS[i][3].dup.force_encoding("UTF-8") }
# StringInput from SpriteWindow + Essentials Marshal hack
t = $RGSS_SCRIPTS[54][3].b.lines
a = t.index { |l| l =~ /^class StringInput/ }; b = t[a..].index { |l| l =~ /^end/ } + a
eval(t[a..b].join.force_encoding("UTF-8"), TOPLEVEL_BINDING)
eval(t[2251..2291].join.force_encoding("UTF-8"), TOPLEVEL_BINDING)
data = Marshal.dump([["hello", "Welt"], {1 => 2}]) + Marshal.dump(:second)
StringInput.open(data) { |f| p Marshal.load(f); p Marshal.load(f); p f.eof? }
Marshal.neverload = true; p Marshal.load(StringInput.new("raw")).class; Marshal.neverload = false
eval(src[247], TOPLEVEL_BINDING, "RGSS Linker"); puts "linker ok"
eval(src[248], TOPLEVEL_BINDING, "FmodEx"); puts "fmodex script ok"
$PokemonSystem = Struct.new(:bgmvolume, :sevolume).new(50, 50)
Audio.bgm_play("Audio/BGM/Title", 100, 100)
