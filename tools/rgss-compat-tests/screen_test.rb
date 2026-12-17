require "zlib"
module System; def self.is_windows?; false; end; end
module Graphics; def self.resize_screen(w, h); puts "C resize_screen #{w}x#{h}"; end; def self.update; end; end
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
puts $RGSS_SCRIPTS[2][3].b.lines.last(2).join
eval($RGSS_SCRIPTS[2][3].dup.force_encoding("UTF-8"), TOPLEVEL_BINDING, "Settings") rescue puts("settings: #{$!.class} #{$!.message[0,150]}")
