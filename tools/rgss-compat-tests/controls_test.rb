# Uranium's own controls (PSystem_SetControls): every RGSS button and the
# extra START/SELECT buttons reach the game through GetAsyncKeyState.
require "zlib"
$pad = {}; $live = {}; $ctl = {}; $ctl_live = {}
module System; def self.is_windows?; false; end; def self.puts(s); Kernel.puts(s); end; end
module Input
  MOUSELEFT=38; MOUSERIGHT=40; MOUSEMIDDLE=39
  def self.update; $pad = $live.dup; $ctl = $ctl_live.dup; end
  def self.press?(b); !!$pad[b]; end
  def self.raw_key_states; Array.new(512, false); end
  module Controller; def self.pressex?(b); !!$ctl[b]; end; end
end
module Graphics; def self.update; end; end
class Win32API
  def initialize(dll, func, *a); raise "no native"; end
  def call(*a); 0; end
end
def _INTL(*a); a[0]; end
class PokemonSystem; end
class Window_DrawableCommand; end
class Window_DrawableCommand; def initialize(*a); end; end
load "/u/tools/win32_wrap.rb"
load "/u/tools/rgss_compat.rb"
s = Marshal.load(File.binread("/u/Scripts.rxdata"))
[162, 163].each { |i| eval(Zlib::Inflate.inflate(s[i][2]).force_encoding("UTF-8"), TOPLEVEL_BINDING, s[i][1]) rescue (puts "eval #{i}: #{$!.class} #{$!.message[0,120]}") }
frame = lambda { Graphics.update; Input.update }
names = { 2=>"DOWN", 4=>"LEFT", 6=>"RIGHT", 8=>"UP", 11=>"A(Run)", 12=>"B(Cancel/Menu)", 13=>"C(Action)", 17=>"L(Scroll up)", 18=>"R(Scroll down)", 25=>"F5(Key items)" }
ok = true
check = lambda do |label, want|
  frame.call; frame.call
  got = names.keys.select { |b| Input.press?(b) }
  trig = want.all? { |b| Input.press?(b) }
  ok &&= (got == want)
  puts format("%-26s -> %-40s %s", label, got.map { |b| names[b] }.join(", "), got == want ? "OK" : "FAIL (want #{want.map { |b| names[b] }.join(', ')})")
  $live = {}; $ctl_live = {}; 3.times { frame.call }
end
3.times { frame.call }
check.call("nothing", [])
{ 2=>[2], 4=>[4], 6=>[6], 8=>[8], 11=>[11], 12=>[12], 13=>[13], 17=>[17], 18=>[18] }.each { |b, w| $live = { b => true }; check.call("mkxp-z button #{names[b]}", w) }
$ctl_live = { START: true }; check.call("START", [12])
$ctl_live = { BACK: true }; check.call("SELECT", [25])
# trigger once on START
$ctl_live = { START: true }; frame.call; t1 = Input.trigger?(Input::B); frame.call; t2 = Input.trigger?(Input::B)
puts "START trigger once: #{t1 && !t2 ? 'OK' : "FAIL #{t1} #{t2}"}"; ok &&= t1 && !t2
$ctl_live = {}; 3.times { frame.call }
# player remaps Action to Space only: the pad's C must follow
$PokemonSystem.gameControls.each { |c| c.keyCode = 0x20 if c.controlAction == "Action" }
$PokemonSystem.gameControls.reject! { |c| c.controlAction == "Action" && c != $PokemonSystem.gameControls.find { |x| x.controlAction == "Action" } }
31.times { frame.call }
$live = { 13 => true }; check.call("C after remap to Space", [13])
puts ok ? "controls: all OK" : "controls: FAILED"
