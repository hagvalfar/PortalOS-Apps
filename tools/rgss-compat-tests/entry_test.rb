require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
load "/u/tools/rgss_compat.rb"
$RGSS_SCRIPTS.each_with_index { |s, i| s[3].b.lines.each { |l| puts "#{i}: #{l.strip}" if l =~ /USEKEYBOARDTEXTENTRY\s*=/ } }
bad = $RGSS_SCRIPTS.each_with_index.count { |s, i| (RubyVM::InstructionSequence.compile(s[3].dup.force_encoding("UTF-8"), "#{i}"); false) rescue (puts "SYNTAX #{i}"; true) }
puts "compile errors: #{bad}"
# evaluate the Settings constant and check which entry scene pbEnterText picks
eval($RGSS_SCRIPTS[2][3].b.lines.grep(/USEKEYBOARDTEXTENTRY/).join.force_encoding("UTF-8"), TOPLEVEL_BINDING)
puts "USEKEYBOARDTEXTENTRY=#{USEKEYBOARDTEXTENTRY} -> #{USEKEYBOARDTEXTENTRY ? 'PokemonEntryScene (PC keyboard)' : 'PokemonEntryScene2 (on-screen)'}"
