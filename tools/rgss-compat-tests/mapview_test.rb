require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
lines = []
$RGSS_SCRIPTS.each_with_index { |s, i| s[3].b.lines.each { |l| lines << "#{i}: #{l.strip}" if l =~ /^\s*MAPVIEWMODE\s*=/ } }
puts lines
eval($RGSS_SCRIPTS[2][3].b.lines.grep(/^\s*MAPVIEWMODE\s*=/).join.force_encoding("UTF-8"), TOPLEVEL_BINDING)
puts "MAPVIEWMODE=#{MAPVIEWMODE} -> #{MAPVIEWMODE == 0 ? 'OK (mkxp-z Tilemap)' : 'FAIL (Ruby CustomTilemap)'}"
