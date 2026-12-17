require 'zlib'
scripts = Marshal.load(File.binread(ARGV[0]))
scripts.each { |s| s[3] = Zlib::Inflate.inflate(s[2]).force_encoding('UTF-8') }
$RGSS_SCRIPTS = scripts
load ARGV[1]
src = scripts[54][3].lines
a = src.index { |l| l =~ /^\s*module WordRegexp/ }
b = (a + 1...src.size).find { |k| src[k] =~ /^  end\b/ }
eval("module ChineseUtils\n" + src[a..b].join + "\nend\n")
loop_line = scripts[55][3].lines[16]
re_src = loop_line[/slice!\((\/.*\/[a-z]*)\)\)/, 1]
re = eval(re_src)
text = "Pokémon Uranium: 漢字テスト、１２３ ＡＢＣ “Hello”, wörld!\nZweite Zeile."
parts = []
t = text.dup
while (c = t.slice!(re)) != nil
  parts << c
end
p parts
puts "rest=#{t.inspect}"
puts "CJ match: #{ChineseUtils::WordRegexp::CJ.match('テスト').inspect}"
