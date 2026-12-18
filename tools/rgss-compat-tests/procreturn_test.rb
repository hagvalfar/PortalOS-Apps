# Ruby 1.8 `return` in proc { }: rewritten to `next` (Uranium: LocalJumpError
# in PField_HiddenMoves when talking to the first NPC).
require "zlib"
$RGSS_SCRIPTS = Marshal.load(File.binread("/u/Scripts.rxdata"))
$RGSS_SCRIPTS.each { |s| s[3] = Zlib::Inflate.inflate(s[2]) }
orig = $RGSS_SCRIPTS.map { |s| s[3].b.dup }
load "/u/tools/rgss_compat.rb"
puts "Ripper: #{defined?(Ripper) ? 'yes' : 'no'}; $LOADED_FEATURES ripper: #{$LOADED_FEATURES.grep(/ripper/).map { |f| File.basename(f) }.join(' ')}"
bad = $RGSS_SCRIPTS.each_with_index.count { |s, i| (RubyVM::InstructionSequence.compile(s[3].dup.force_encoding("UTF-8"), "#{i}"); false) rescue (puts "SYNTAX #{i}: #{$!.message[0,150]}"; true) }
puts "compile errors: #{bad}"
left = 0
$RGSS_SCRIPTS.each_with_index do |s, i|
  a = orig[i].lines; b = s[3].b.lines
  a.each_with_index { |l, n| (left += 1; puts "  odd #{i}:#{n+1} #{l.strip[0,90]} -> #{b[n].to_s.strip[0,90]}") if b[n] != l && b[n] !~ /\bnext\b/ && l =~ /\breturn\b/ }
end
puts "changed lines that are not return->next: #{left}"
puts "sample 100:650 #{$RGSS_SCRIPTS[100][3].b.lines[649].strip}"
puts "        100:663 #{$RGSS_SCRIPTS[100][3].b.lines[662].strip}"
# run the surf handler from the crash: each `return` must leave the block, not raise
class Events; @h = []; def self.onAction; self; end; def self.+(p); (@h ||= []) << p; self; end; def self.onAction=(x); end; def self.handlers; @h; end; end
src = $RGSS_SCRIPTS[100][3].b
blk = src.lines[648..663].join.force_encoding("UTF-8")
class PG; attr_accessor :surfing; end; $PokemonGlobal = PG.new; $PokemonGlobal.surfing = true
eval(blk, TOPLEVEL_BINDING)
r = (Events.handlers.last.call(nil, nil); "returned normally") rescue "#{$!.class}: #{$!.message}"
puts "onAction handler while surfing: #{r}"
