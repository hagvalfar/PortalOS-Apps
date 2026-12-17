require 'zlib'
scripts = Marshal.load(File.binread(ARGV[0]))
scripts.each { |s| s[3] = Zlib::Inflate.inflate(s[2]).force_encoding('UTF-8') }
orig = scripts.map { |s| s[3].dup }
$RGSS_SCRIPTS = scripts
load ARGV[1]
bad = 0
scripts.each_with_index do |s, i|
  if s[3] != orig[i]
    o = orig[i].lines; n = s[3].lines
    o.each_index { |k| puts "  #{i}:#{k + 1}\n    - #{o[k].strip[0,160]}\n    + #{n[k].strip[0,160]}" if o[k] != n[k] }
  end
  begin
    RubyVM::InstructionSequence.compile(s[3], format('%03d:%s', i, s[1]))
  rescue SyntaxError => e
    bad += 1; puts e.message.lines.first.strip[0, 300]
  end
end
puts "#{scripts.size} scripts, #{bad} with syntax errors"
# The rewritten regexes still match what they meant:
puts("１２３" =~ /(?:[\u{ff10}-\u{ff19}])/ ? "fullwidth digits ok" : "fullwidth digits FAIL")
