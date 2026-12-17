require "zlib"
$pad = {}; $live = {}; $cupdates = 0
module System; def self.is_windows?; false; end; def self.puts(s); Kernel.puts(s); end; end
module Input
  MOUSELEFT=38; MOUSERIGHT=40; MOUSEMIDDLE=39
  def self.update; $cupdates += 1; $pad = $live.dup; end
  def self.press?(b); !!$pad[b]; end
  def self.raw_key_states; Array.new(512, false); end
end
module Graphics; def self.update; end; end
class Win32API
  def initialize(dll, func, *a); raise "no native"; end
  def call(*a); 0; end
end
load "/u/tools/win32_wrap.rb"
load "/u/tools/rgss_compat.rb"
s = Marshal.load(File.binread("/u/Scripts.rxdata"))
[162, 256].each { |i| eval(Zlib::Inflate.inflate(s[i][2]).force_encoding("UTF-8"), TOPLEVEL_BINDING, s[i][1]) rescue (puts "eval #{i}: #{$!.class} #{$!.message[0,120]}") }
frame = lambda { Graphics.update; Input.update }
3.times { frame.call }
puts "idle: C=#{Input.trigger?(Input::C)} down=#{Input.trigger?(Input::DOWN)}"
$live = {13 => true}; frame.call
puts "pad A pressed: C trigger=#{Input.trigger?(Input::C)} press=#{Input.press?(Input::C)}"
frame.call
puts "held: C trigger=#{Input.trigger?(Input::C)} press=#{Input.press?(Input::C)}"
$live = {}; $live[2] = true; frame.call
puts "down: trigger=#{Input.trigger?(Input::DOWN)} dir4=#{Input.dir4}"
$live = {}; frame.call
puts "released: press C=#{Input.press?(Input::C)} down=#{Input.press?(Input::DOWN)}"
puts "C updates: #{$cupdates} for 8 frames"
